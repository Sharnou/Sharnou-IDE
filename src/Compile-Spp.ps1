[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string] $ProjectRoot,
    [Parameter(Mandatory = $true)][string] $Source,
    [string] $Output = 'Build/Runtime/honour-war.sppc.json',
    [string] $Receipt = '',
    [string] $ProjectId = 'honour-war'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$parserVersion = 'spp-source/1'
$compilerVersion = 'sharnou-spp-compiler/1'
$utf8Strict = [System.Text.UTF8Encoding]::new($false, $true)
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)

. (Join-Path $PSScriptRoot 'ProjectContract.ps1')

function Get-SppSha256Bytes {
    param([Parameter(Mandatory = $true)][byte[]] $Bytes)

    $algorithm = [System.Security.Cryptography.SHA256]::Create()
    try {
        $digest = $algorithm.ComputeHash($Bytes)
        return ([BitConverter]::ToString($digest)).Replace('-', '').ToLowerInvariant()
    } finally {
        $algorithm.Dispose()
    }
}

function ConvertTo-SppDeterministicJson {
    param([Parameter(Mandatory = $true)][object] $Value)

    $json = ConvertTo-Json -InputObject $Value -Depth 24
    $normalized = $json.Replace(([string][char]13 + [string][char]10), [string][char]10)
    $normalized = $normalized.TrimEnd([char[]]@([char]10, [char]13))
    return $normalized + [string][char]10
}

function Get-SppTokens {
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string] $Line,
        [Parameter(Mandatory = $true)][int] $LineNumber
    )

    $tokens = New-Object 'System.Collections.Generic.List[string]'
    $index = 0

    while ($index -lt $Line.Length) {
        while ($index -lt $Line.Length -and
            ([char]$Line[$index] -eq [char]0x20 -or [char]$Line[$index] -eq [char]0x09)) {
            $index++
        }

        if ($index -ge $Line.Length) { break }
        if (($index + 1) -lt $Line.Length -and
            [char]$Line[$index] -eq '/' -and [char]$Line[$index + 1] -eq '/') {
            break
        }

        if ([char]$Line[$index] -eq '"') {
            $index++
            $builder = New-Object System.Text.StringBuilder
            $closed = $false

            while ($index -lt $Line.Length) {
                $character = [char]$Line[$index]
                $index++

                if ($character -eq '"') {
                    $closed = $true
                    break
                }

                if ($character -eq '\') {
                    if ($index -ge $Line.Length) {
                        throw ("SPP line {0}: incomplete quoted-string escape." -f $LineNumber)
                    }
                    $escape = [char]$Line[$index]
                    $index++
                    switch -CaseSensitive ([string]$escape) {
                        '"' { [void]$builder.Append('"') }
                        '\' { [void]$builder.Append('\') }
                        'n' { [void]$builder.Append([char]0x0A) }
                        't' { [void]$builder.Append([char]0x09) }
                        default { throw ("SPP line {0}: unsupported quoted-string escape '\{1}'." -f $LineNumber, $escape) }
                    }
                    continue
                }

                if ([int]$character -lt 0x20) {
                    throw ("SPP line {0}: control characters are forbidden inside quoted tokens." -f $LineNumber)
                }
                [void]$builder.Append($character)
            }

            if (-not $closed) {
                throw ("SPP line {0}: unterminated quoted token." -f $LineNumber)
            }
            if ($index -lt $Line.Length -and
                [char]$Line[$index] -ne [char]0x20 -and [char]$Line[$index] -ne [char]0x09) {
                throw ("SPP line {0}: a quoted token must be followed by whitespace or a comment." -f $LineNumber)
            }
            $tokens.Add($builder.ToString())
            continue
        }

        $start = $index
        while ($index -lt $Line.Length -and
            [char]$Line[$index] -ne [char]0x20 -and [char]$Line[$index] -ne [char]0x09) {
            $index++
        }
        $token = $Line.Substring($start, $index - $start)
        if ($token.StartsWith('//', [StringComparison]::Ordinal)) { break }
        if ($token.IndexOf([char]0) -ge 0) {
            throw ("SPP line {0}: NUL characters are forbidden." -f $LineNumber)
        }
        $tokens.Add($token)
    }

    return ,$tokens.ToArray()
}

function Assert-SppIdentifier {
    param(
        [Parameter(Mandatory = $true)][string] $Value,
        [Parameter(Mandatory = $true)][string] $Label,
        [Parameter(Mandatory = $true)][int] $LineNumber
    )

    if ($Value -cnotmatch '^[A-Za-z][A-Za-z0-9_.-]{0,127}$') {
        throw ("SPP line {0}: {1} must be a stable identifier (letter followed by letters, digits, '.', '_' or '-')." -f $LineNumber, $Label)
    }
}

function ConvertTo-SppFiniteNumber {
    param(
        [Parameter(Mandatory = $true)][string] $Token,
        [Parameter(Mandatory = $true)][string] $Axis,
        [Parameter(Mandatory = $true)][int] $LineNumber
    )

    if ($Token -cnotmatch '^-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?$') {
        throw ("SPP line {0}: coordinate {1} is not a valid invariant-culture finite number." -f $LineNumber, $Axis)
    }

    [double]$number = 0
    if (-not [double]::TryParse(
        $Token,
        [Globalization.NumberStyles]::Float,
        [Globalization.CultureInfo]::InvariantCulture,
        [ref]$number
    ) -or [double]::IsNaN($number) -or [double]::IsInfinity($number)) {
        throw ("SPP line {0}: coordinate {1} is outside the finite numeric range." -f $LineNumber, $Axis)
    }

    return $number
}

function Add-SppAssetReference {
    param(
        [Parameter(Mandatory = $true)][System.Collections.Generic.Dictionary[string, object]] $AssetReferences,
        [Parameter(Mandatory = $true)][string] $ProjectRoot,
        [Parameter(Mandatory = $true)][string] $RelativePath,
        [Parameter(Mandatory = $true)][string] $ExpectedExtension,
        [Parameter(Mandatory = $true)][int] $LineNumber
    )

    if ([IO.Path]::GetExtension($RelativePath) -ine $ExpectedExtension) {
        throw ("SPP line {0}: asset reference '{1}' must use the {2} extension." -f $LineNumber, $RelativePath, $ExpectedExtension)
    }

    try {
        $resolved = Resolve-SharnouProjectRelativePath -ProjectRoot $ProjectRoot -RelativePath $RelativePath -RequireExistingFile
    } catch {
        throw ("SPP line {0}: asset reference '{1}' was rejected: {2}" -f $LineNumber, $RelativePath, $_.Exception.Message)
    }

    $normalized = $RelativePath.Replace('\', '/')
    $hash = Get-SharnouSha256 -Path $resolved

    if ($AssetReferences.ContainsKey($normalized)) {
        if ($AssetReferences[$normalized].sha256 -cne $hash) {
            throw ("SPP line {0}: asset '{1}' changed while compilation was running." -f $LineNumber, $normalized)
        }
    } else {
        $AssetReferences.Add($normalized, [pscustomobject][ordered]@{
            path = $normalized
            format = $ExpectedExtension
            sha256 = $hash
            byte_length = [long](Get-Item -LiteralPath $resolved).Length
        })
    }

    return $normalized
}

if ([string]::IsNullOrWhiteSpace($ProjectRoot)) {
    throw 'ProjectRoot must identify the project root.'
}
if ([string]::IsNullOrWhiteSpace($ProjectId) -or $ProjectId -cne 'honour-war') {
    throw "This SPP compiler contract currently admits only canonical project id 'honour-war'."
}

$root = Get-SharnouCanonicalProjectRoot -ProjectRoot $ProjectRoot
$sourcePath = Resolve-SharnouProjectRelativePath -ProjectRoot $root -RelativePath $Source -RequireExistingFile
$sourceRelative = $Source.Replace('\', '/')

if ([string]::IsNullOrWhiteSpace($Receipt)) {
    $Receipt = $Output + '.receipt.json'
}
$outputPath = Resolve-SharnouProjectRelativePath -ProjectRoot $root -RelativePath $Output
$receiptPath = Resolve-SharnouProjectRelativePath -ProjectRoot $root -RelativePath $Receipt

if ([string]::Equals($sourcePath, $outputPath, [StringComparison]::OrdinalIgnoreCase) -or
    [string]::Equals($sourcePath, $receiptPath, [StringComparison]::OrdinalIgnoreCase) -or
    [string]::Equals($outputPath, $receiptPath, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'SPP source, bytecode output and receipt paths must be distinct.'
}

[byte[]]$sourceBytes = [IO.File]::ReadAllBytes($sourcePath)
if ($sourceBytes.Length -gt 4194304) {
    throw 'SPP source exceeds the 4 MiB contract limit.'
}
if ($sourceBytes.Length -eq 0) { throw 'SPP source is empty.' }
if ($sourceBytes.Length -ge 3 -and $sourceBytes[0] -eq 0xEF -and $sourceBytes[1] -eq 0xBB -and $sourceBytes[2] -eq 0xBF) {
    throw 'SPP source rejects a UTF-8 BOM.'
}
try {
    $sourceText = $utf8Strict.GetString($sourceBytes)
} catch {
    throw 'SPP source is not valid UTF-8.'
}
if ($sourceText.Contains([string][char]13)) { throw 'SPP source must use LF line endings only.' }
if ($sourceText.Contains([string][char]0xFEFF)) { throw 'SPP source rejects embedded Unicode BOM characters.' }
if (-not $sourceText.EndsWith([string][char]10, [StringComparison]::Ordinal)) {
    throw 'SPP source must end with exactly one LF newline.'
}
if ($sourceText.EndsWith(([string][char]10 + [string][char]10), [StringComparison]::Ordinal)) {
    throw 'SPP source must end with exactly one LF newline.'
}

$lines = $sourceText.Split([char]10)
if ($lines.Length -gt 100000) { throw 'SPP source exceeds the 100,000-line contract limit.' }
$headerSeen = $false
$commands = New-Object 'System.Collections.Generic.List[object]'
$assetReferences = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::Ordinal)
$spawnedActors = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
$projectBindCount = 0

for ($lineIndex = 0; $lineIndex -lt $lines.Length; $lineIndex++) {
    $lineNumber = $lineIndex + 1
    $line = [string]$lines[$lineIndex]
    if ($line.Length -gt 16384) { throw ("SPP line {0} exceeds the 16 Ki-character limit." -f $lineNumber) }

    if (-not $headerSeen) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        if ($line -cnotmatch '^// sppVersion: 1$') {
            throw 'SPP source must begin with the exact version header: // sppVersion: 1'
        }
        $headerSeen = $true
        continue
    }

    if ($line -match '^\s*//\s*sppVersion:') {
        throw ("SPP line {0}: the source-version header may appear only once at the beginning." -f $lineNumber)
    }

    $tokens = Get-SppTokens -Line $line -LineNumber $lineNumber
    if ($tokens.Count -eq 0) { continue }

    switch -CaseSensitive ([string]$tokens[0]) {
        'project_bind' {
            if ($tokens.Count -ne 2) { throw ("SPP line {0}: project_bind requires exactly one project id." -f $lineNumber) }
            $projectBindCount++
            if ($projectBindCount -ne 1 -or $commands.Count -ne 0) {
                throw ("SPP line {0}: project_bind must occur exactly once and be the first command." -f $lineNumber)
            }
            if ($tokens[1] -cne $ProjectId) {
                throw ("SPP line {0}: only canonical project '{1}' may be bound." -f $lineNumber, $ProjectId)
            }
            $commands.Add([pscustomobject][ordered]@{
                op = 'project_bind'
                project = [string]$tokens[1]
                line = $lineNumber
            })
        }

        'generate_content' {
            if ($tokens.Count -ne 2 -or [string]::IsNullOrWhiteSpace([string]$tokens[1])) {
                throw ("SPP line {0}: generate_content requires exactly one non-empty domain." -f $lineNumber)
            }
            if ($tokens[1].Length -gt 128 -or $tokens[1] -match '[\x00-\x1F]') {
                throw ("SPP line {0}: content domain exceeds the allowed size or contains control characters." -f $lineNumber)
            }
            $commands.Add([pscustomobject][ordered]@{
                op = 'generate_content'
                domain = [string]$tokens[1]
                line = $lineNumber
            })
        }

        'actor_spawn' {
            if ($tokens.Count -ne 2) { throw ("SPP line {0}: actor_spawn requires exactly one actor id." -f $lineNumber) }
            Assert-SppIdentifier -Value ([string]$tokens[1]) -Label 'actor id' -LineNumber $lineNumber
            if (-not $spawnedActors.Add([string]$tokens[1])) {
                throw ("SPP line {0}: actor id '{1}' is duplicated." -f $lineNumber, $tokens[1])
            }
            $commands.Add([pscustomobject][ordered]@{
                op = 'actor_spawn'
                actor = [string]$tokens[1]
                line = $lineNumber
            })
        }

        'set_pos' {
            if ($tokens.Count -ne 4) { throw ("SPP line {0}: set_pos requires exactly x, y and z." -f $lineNumber) }
            $x = ConvertTo-SppFiniteNumber -Token ([string]$tokens[1]) -Axis 'x' -LineNumber $lineNumber
            $y = ConvertTo-SppFiniteNumber -Token ([string]$tokens[2]) -Axis 'y' -LineNumber $lineNumber
            $z = ConvertTo-SppFiniteNumber -Token ([string]$tokens[3]) -Axis 'z' -LineNumber $lineNumber
            $commands.Add([pscustomobject][ordered]@{
                op = 'set_pos'
                x = $x
                y = $y
                z = $z
                line = $lineNumber
            })
        }

        'bind_mesh' {
            if ($tokens.Count -ne 2) { throw ("SPP line {0}: bind_mesh requires exactly one mesh id." -f $lineNumber) }
            Assert-SppIdentifier -Value ([string]$tokens[1]) -Label 'mesh id' -LineNumber $lineNumber
            $commands.Add([pscustomobject][ordered]@{
                op = 'bind_mesh'
                mesh = [string]$tokens[1]
                line = $lineNumber
            })
        }

        'texture_asset' {
            if ($tokens.Count -ne 2) { throw ("SPP line {0}: texture_asset requires exactly one KTX2 path." -f $lineNumber) }
            $path = Add-SppAssetReference -AssetReferences $assetReferences -ProjectRoot $root -RelativePath ([string]$tokens[1]) -ExpectedExtension '.ktx2' -LineNumber $lineNumber
            $commands.Add([pscustomobject][ordered]@{
                op = 'texture_asset'
                asset = $path
                line = $lineNumber
            })
        }

        'texture_avif' {
            if ($tokens.Count -ne 2) { throw ("SPP line {0}: texture_avif requires exactly one AVIF path." -f $lineNumber) }
            $path = Add-SppAssetReference -AssetReferences $assetReferences -ProjectRoot $root -RelativePath ([string]$tokens[1]) -ExpectedExtension '.avif' -LineNumber $lineNumber
            $commands.Add([pscustomobject][ordered]@{
                op = 'texture_avif'
                asset = $path
                line = $lineNumber
            })
        }

        default {
            throw ("SPP line {0}: unknown operation '{1}'." -f $lineNumber, $tokens[0])
        }
    }
}

if (-not $headerSeen) { throw 'SPP source version header is missing.' }
if ($projectBindCount -ne 1) { throw "SPP source must bind exactly one canonical project." }
if ($commands.Count -eq 0) { throw 'SPP source contains no executable commands.' }

$sourceSha256 = Get-SppSha256Bytes -Bytes $sourceBytes
$orderedAssets = New-Object 'System.Collections.Generic.List[object]'
$assetKeys = [string[]]@($assetReferences.Keys)
[Array]::Sort($assetKeys, [System.StringComparer]::Ordinal)
foreach ($assetKey in $assetKeys) {
    $orderedAssets.Add($assetReferences[$assetKey])
}

$bytecodeDocument = [pscustomobject][ordered]@{
    schema = 'sharnou-bytecode/1'
    ide_id = 'Sharnou-IDE'
    engine_id = 'SharnouEngine'
    project_id = $ProjectId
    source = $sourceRelative
    commands = @($commands.ToArray())
}
$bytecodeText = ConvertTo-SppDeterministicJson -Value $bytecodeDocument
[byte[]]$bytecodeBytes = $utf8NoBom.GetBytes($bytecodeText)
$bytecodeSha256 = Get-SppSha256Bytes -Bytes $bytecodeBytes

$receiptDocument = [pscustomobject][ordered]@{
    schema = 'sharnou-spp-build-receipt/1'
    parser_version = $parserVersion
    compiler_version = $compilerVersion
    project_id = $ProjectId
    source = [pscustomobject][ordered]@{
        path = $sourceRelative
        sha256 = $sourceSha256
        byte_length = [long]$sourceBytes.Length
    }
    bytecode = [pscustomobject][ordered]@{
        schema = 'sharnou-bytecode/1'
        path = $Output.Replace('\', '/')
        sha256 = $bytecodeSha256
        byte_length = [long]$bytecodeBytes.Length
    }
    asset_references = @($orderedAssets.ToArray())
    command_count = [int]$commands.Count
}
$receiptText = ConvertTo-SppDeterministicJson -Value $receiptDocument
[byte[]]$receiptBytes = $utf8NoBom.GetBytes($receiptText)
$receiptSha256 = Get-SppSha256Bytes -Bytes $receiptBytes

foreach ($target in @($outputPath, $receiptPath)) {
    $parent = [IO.Path]::GetDirectoryName($target)
    if (-not (Test-Path -LiteralPath $parent -PathType Container)) {
        [void][IO.Directory]::CreateDirectory($parent)
    }
}

$transactionId = [Guid]::NewGuid().ToString('N')
$outputStage = $outputPath + '.' + $transactionId + '.stage'
$receiptStage = $receiptPath + '.' + $transactionId + '.stage'
$outputBackup = $outputPath + '.' + $transactionId + '.backup'
$receiptBackup = $receiptPath + '.' + $transactionId + '.backup'
$outputExisted = Test-Path -LiteralPath $outputPath -PathType Leaf
$receiptExisted = Test-Path -LiteralPath $receiptPath -PathType Leaf
$outputPromoted = $false
$receiptPromoted = $false
$committed = $false

try {
    [IO.File]::WriteAllBytes($outputStage, $bytecodeBytes)
    [IO.File]::WriteAllBytes($receiptStage, $receiptBytes)

    if ($outputExisted) {
        [IO.File]::Replace($outputStage, $outputPath, $outputBackup)
    } else {
        [IO.File]::Move($outputStage, $outputPath)
    }
    $outputPromoted = $true

    if ($receiptExisted) {
        [IO.File]::Replace($receiptStage, $receiptPath, $receiptBackup)
    } else {
        [IO.File]::Move($receiptStage, $receiptPath)
    }
    $receiptPromoted = $true

    if ((Get-SppSha256Bytes -Bytes ([IO.File]::ReadAllBytes($outputPath))) -cne $bytecodeSha256) {
        throw 'Published SPP bytecode does not match its expected SHA-256.'
    }
    if ((Get-SppSha256Bytes -Bytes ([IO.File]::ReadAllBytes($receiptPath))) -cne $receiptSha256) {
        throw 'Published SPP receipt does not match its expected SHA-256.'
    }

    $committed = $true
} catch {
    if (-not $committed) {
        if ($receiptPromoted -and (Test-Path -LiteralPath $receiptPath -PathType Leaf)) {
            Remove-Item -LiteralPath $receiptPath -Force -ErrorAction SilentlyContinue
            if ($receiptExisted -and (Test-Path -LiteralPath $receiptBackup -PathType Leaf)) {
                [IO.File]::Move($receiptBackup, $receiptPath)
            }
        }
        if ($outputPromoted -and (Test-Path -LiteralPath $outputPath -PathType Leaf)) {
            Remove-Item -LiteralPath $outputPath -Force -ErrorAction SilentlyContinue
            if ($outputExisted -and (Test-Path -LiteralPath $outputBackup -PathType Leaf)) {
                [IO.File]::Move($outputBackup, $outputPath)
            }
        }
    }
    throw
} finally {
    foreach ($temporary in @($outputStage,$receiptStage)) {
        if (Test-Path -LiteralPath $temporary -PathType Leaf) {
            Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue
        }
    }
    if ($committed) {
        foreach ($backup in @($outputBackup,$receiptBackup)) {
            if (Test-Path -LiteralPath $backup -PathType Leaf) {
                Remove-Item -LiteralPath $backup -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Write-Host ("PASS: compiled {0} SPP commands from {1}." -f $commands.Count, $sourceRelative)
Write-Host ("Bytecode SHA-256: {0}" -f $bytecodeSha256)
Write-Host ("Receipt SHA-256: {0}" -f $receiptSha256)
