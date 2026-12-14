[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Source,
    [Parameter(Mandatory = $true)][string]$Output,
    [Parameter(Mandatory = $true)][string]$ProjectRoot,
    [string]$AssetManifest = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'StrictJson.ps1')

function Get-SppSha256 {
    param([byte[]]$Bytes)
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        return ([BitConverter]::ToString($sha.ComputeHash($Bytes))).Replace('-', '').ToLowerInvariant()
    } finally {
        $sha.Dispose()
    }
}

function Read-SppQuotedToken {
    param([string]$Line, [ref]$Index, [int]$LineNumber)

    if ($Line[$Index.Value] -ne '"') {
        throw ("Line " + $LineNumber + ": expected quoted string.")
    }
    $Index.Value++
    $builder = New-Object System.Text.StringBuilder

    while ($Index.Value -lt $Line.Length) {
        $c = $Line[$Index.Value]
        $code = [int][char]$c

        if ($code -eq 34) {
            $Index.Value++
            return $builder.ToString()
        }

        if ($code -eq 92) {
            $Index.Value++
            if ($Index.Value -ge $Line.Length) {
                throw ("Line " + $LineNumber + ": incomplete string escape.")
            }
            $escape = $Line[$Index.Value]
            $Index.Value++
            switch ([string]$escape) {
                '"' { [void]$builder.Append('"') }
                '\' { [void]$builder.Append('\') }
                'n' { [void]$builder.Append([char]10) }
                'r' { [void]$builder.Append([char]13) }
                't' { [void]$builder.Append([char]9) }
                'u' {
                    if (($Index.Value + 4) -gt $Line.Length) {
                        throw ("Line " + $LineNumber + ": incomplete Unicode escape.")
                    }
                    $hex = $Line.Substring($Index.Value, 4)
                    if ($hex -notmatch '\A[0-9A-Fa-f]{4}\z') {
                        throw ("Line " + $LineNumber + ": malformed Unicode escape.")
                    }
                    $unit = [Convert]::ToInt32($hex, 16)
                    $Index.Value += 4
                    if ($unit -ge 0xD800 -and $unit -le 0xDFFF) {
                        throw ("Line " + $LineNumber + ": surrogate escapes are not supported in SPP strings; use valid UTF-8 text.")
                    }
                    [void]$builder.Append([char]$unit)
                }
                default { throw ("Line " + $LineNumber + ": unsupported string escape.") }
            }
        } else {
            if ($code -lt 0x20) {
                throw ("Line " + $LineNumber + ": unescaped control character in string.")
            }
            if ([char]::IsHighSurrogate([char]$c)) {
                if (($Index.Value + 1) -ge $Line.Length -or
                    -not [char]::IsLowSurrogate([char]$Line[$Index.Value + 1])) {
                    throw ("Line " + $LineNumber + ": unpaired high surrogate in string.")
                }
                [void]$builder.Append([char]$c)
                [void]$builder.Append([char]$Line[$Index.Value + 1])
                $Index.Value += 2
            } elseif ([char]::IsLowSurrogate([char]$c)) {
                throw ("Line " + $LineNumber + ": unpaired low surrogate in string.")
            } else {
                [void]$builder.Append([char]$c)
                $Index.Value++
            }
        }

        if ($builder.Length -gt 4096) {
            throw ("Line " + $LineNumber + ": SPP string exceeds 4096 UTF-16 characters.")
        }
    }

    throw ("Line " + $LineNumber + ": unterminated quoted string.")
}

function Read-SppTokens {
    param([string]$Line, [int]$LineNumber)

    $tokens = New-Object System.Collections.Generic.List[string]
    $index = 0
    while ($index -lt $Line.Length) {
        while ($index -lt $Line.Length -and ([char]::IsWhiteSpace($Line[$index]))) {
            $index++
        }
        if ($index -ge $Line.Length) { break }

        if ($Line[$index] -eq '"') {
            $token = Read-SppQuotedToken -Line $Line -Index ([ref]$index) -LineNumber $LineNumber
            if ($index -lt $Line.Length -and -not [char]::IsWhiteSpace($Line[$index])) {
                throw ("Line " + $LineNumber + ": quoted token must be followed by whitespace or end of line.")
            }
            $tokens.Add($token)
        } else {
            $start = $index
            while ($index -lt $Line.Length -and -not [char]::IsWhiteSpace($Line[$index])) {
                if ($Line[$index] -eq '"') {
                    throw ("Line " + $LineNumber + ": quote cannot begin inside an unquoted token.")
                }
                $index++
            }
            $tokens.Add($Line.Substring($start, $index - $start))
        }
    }

    return ,$tokens.ToArray()
}

function Assert-SppArity {
    param([string[]]$Tokens, [int]$Expected, [int]$LineNumber, [string]$Command)
    if ($Tokens.Length -ne $Expected) {
        throw ("Line " + $LineNumber + ": " + $Command + " expects " + ($Expected - 1) + " argument(s).")
    }
}

$root = [IO.Path]::GetFullPath($ProjectRoot)
if (-not (Test-Path -LiteralPath $root -PathType Container)) {
    throw "Project root does not exist: $root"
}
$sourceFull = [IO.Path]::GetFullPath($Source)
$rootPrefix = $root.TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
if (-not $sourceFull.StartsWith($rootPrefix, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'SPP source must be located inside the owning project root.'
}
if (-not (Test-Path -LiteralPath $sourceFull -PathType Leaf)) {
    throw "SPP source not found: $sourceFull"
}

$sourceBytes = [IO.File]::ReadAllBytes($sourceFull)
if ($sourceBytes.Length -gt 1048576) { throw 'SPP source exceeds the 1 MiB limit.' }
if ($sourceBytes.Length -ge 3 -and $sourceBytes[0] -eq 0xEF -and $sourceBytes[1] -eq 0xBB -and $sourceBytes[2] -eq 0xBF) {
    throw 'SPP source must be UTF-8 without BOM.'
}
try {
    $sourceText = [System.Text.UTF8Encoding]::new($false, $true).GetString($sourceBytes)
} catch {
    throw ("SPP source is not valid UTF-8: " + $_.Exception.Message)
}
if ($sourceText.IndexOf([char]0) -ge 0) { throw 'SPP source contains a NUL byte.' }

$sourceRelative = $sourceFull.Substring($rootPrefix.Length).Replace('\', '/')
if (-not (Test-SharnouRelativePath -Path $sourceRelative)) {
    throw "SPP source path is not a safe project-relative path: $sourceRelative"
}
$sourceHash = Get-SppSha256 -Bytes $sourceBytes

$commands = New-Object System.Collections.Generic.List[object]
$lineNumber = 0
$projectBound = $false
$assetReferences = New-Object System.Collections.Generic.List[string]

foreach ($rawLine in $sourceText.Split([char]10)) {
    $lineNumber++
    if ($rawLine.Length -gt 16384) { throw ("Line " + $lineNumber + ": exceeds 16384 characters.") }
    $line = ([string]$rawLine).Trim()
    if ([string]::IsNullOrWhiteSpace($line) -or $line.StartsWith('//', [StringComparison]::Ordinal)) {
        continue
    }

    $tokens = Read-SppTokens -Line $line -LineNumber $lineNumber
    if ($tokens.Length -eq 0) { continue }

    $operation = [string]$tokens[0]
    switch -CaseSensitive ($operation) {
        'project_bind' {
            Assert-SppArity -Tokens $tokens -Expected 2 -LineNumber $lineNumber -Command $operation
            if ($projectBound -or $commands.Count -gt 0) {
                throw ("Line " + $lineNumber + ": project_bind must appear exactly once as the first command.")
            }
            if ($tokens[1] -cne 'honour-war') {
                throw ("Line " + $lineNumber + ": this project profile accepts only canonical project 'honour-war'.")
            }
            $projectBound = $true
            $commands.Add([ordered]@{ op = 'project_bind'; project = [string]$tokens[1]; line = $lineNumber })
        }
        'generate_content' {
            Assert-SppArity -Tokens $tokens -Expected 2 -LineNumber $lineNumber -Command $operation
            if ([string]::IsNullOrWhiteSpace($tokens[1])) { throw ("Line " + $lineNumber + ": content domain cannot be empty.") }
            $commands.Add([ordered]@{ op = 'generate_content'; domain = [string]$tokens[1]; line = $lineNumber })
        }
        'actor_spawn' {
            Assert-SppArity -Tokens $tokens -Expected 2 -LineNumber $lineNumber -Command $operation
            if ($tokens[1] -notmatch '\A[a-zA-Z][a-zA-Z0-9_.-]{0,127}\z') {
                throw ("Line " + $lineNumber + ": actor id is not a valid stable identifier.")
            }
            $commands.Add([ordered]@{ op = 'actor_spawn'; actor = [string]$tokens[1]; line = $lineNumber })
        }
        'set_pos' {
            Assert-SppArity -Tokens $tokens -Expected 4 -LineNumber $lineNumber -Command $operation
            $culture = [Globalization.CultureInfo]::InvariantCulture
            $styles = [Globalization.NumberStyles]::Float
            [float]$x = 0
            [float]$y = 0
            [float]$z = 0
            if (-not [float]::TryParse([string]$tokens[1], $styles, $culture, [ref]$x) -or [float]::IsNaN($x) -or [float]::IsInfinity($x)) {
                throw ("Line " + $lineNumber + ": invalid finite x coordinate.")
            }
            if (-not [float]::TryParse([string]$tokens[2], $styles, $culture, [ref]$y) -or [float]::IsNaN($y) -or [float]::IsInfinity($y)) {
                throw ("Line " + $lineNumber + ": invalid finite y coordinate.")
            }
            if (-not [float]::TryParse([string]$tokens[3], $styles, $culture, [ref]$z) -or [float]::IsNaN($z) -or [float]::IsInfinity($z)) {
                throw ("Line " + $lineNumber + ": invalid finite z coordinate.")
            }
            $commands.Add([ordered]@{ op = 'set_pos'; x = $x; y = $y; z = $z; line = $lineNumber })
        }
        'bind_mesh' {
            Assert-SppArity -Tokens $tokens -Expected 2 -LineNumber $lineNumber -Command $operation
            if ($tokens[1] -notmatch '\A[a-zA-Z][a-zA-Z0-9_.-]{0,127}\z') {
                throw ("Line " + $lineNumber + ": mesh id is not a valid stable identifier.")
            }
            $commands.Add([ordered]@{ op = 'bind_mesh'; mesh = [string]$tokens[1]; line = $lineNumber })
        }
        'texture_asset' {
            Assert-SppArity -Tokens $tokens -Expected 2 -LineNumber $lineNumber -Command $operation
            if (-not (Test-SharnouRelativePath -Path $tokens[1])) {
                throw ("Line " + $lineNumber + ": texture asset path must be safe and project-relative.")
            }
            $assetPath = $tokens[1].Replace('\', '/')
            $assetReferences.Add($assetPath)
            $commands.Add([ordered]@{ op = 'texture_asset'; asset = $assetPath; line = $lineNumber })
        }
        'texture_avif' {
            Assert-SppArity -Tokens $tokens -Expected 2 -LineNumber $lineNumber -Command $operation
            if (-not (Test-SharnouRelativePath -Path $tokens[1])) {
                throw ("Line " + $lineNumber + ": AVIF path must be safe and project-relative.")
            }
            $assetPath = $tokens[1].Replace('\', '/')
            if ([IO.Path]::GetExtension($assetPath).ToLowerInvariant() -cne '.avif') {
                throw ("Line " + $lineNumber + ": texture_avif requires a .avif asset.")
            }
            $assetReferences.Add($assetPath)
            $commands.Add([ordered]@{ op = 'texture_avif'; asset = $assetPath; line = $lineNumber })
        }
        default {
            throw ("Line " + $lineNumber + ": unsupported SPP operation '" + $operation + "'.")
        }
    }
}

if (-not $projectBound) { throw 'SPP program must begin with project_bind honour-war.' }
if ($commands.Count -eq 0) { throw 'SPP program contains no commands.' }

$assetManifestHash = $null
if (-not [string]::IsNullOrWhiteSpace($AssetManifest)) {
    $manifestFull = Resolve-SharnouContainedPath -Root $root -RelativePath $AssetManifest -RequireExistingFile
    $assetManifest = Read-SharnouStrictJsonFile -LiteralPath $manifestFull
    if ((Get-SharnouMember -Object $assetManifest -Name 'schema') -cne 'sharnou-asset-manifest/1') {
        throw 'Unsupported asset manifest schema; expected sharnou-asset-manifest/1.'
    }
    $entries = Get-SharnouMember -Object $assetManifest -Name 'assets' -Required
    if ($entries -isnot [array]) { throw 'Asset manifest assets must be an array.' }
    $registered = [System.Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    foreach ($entry in $entries) {
        $path = Get-SharnouMember -Object $entry -Name 'path' -Required
        $hash = Get-SharnouMember -Object $entry -Name 'sha256' -Required
        if ($path -isnot [string] -or -not (Test-SharnouRelativePath -Path $path)) {
            throw 'Asset manifest contains an unsafe asset path.'
        }
        if ($hash -isnot [string] -or $hash -notmatch '\A[0-9A-Fa-f]{64}\z') {
            throw ("Asset manifest has an invalid SHA-256 for '" + $path + "'.")
        }
        $normalized = $path.Replace('\', '/')
        if ($registered.ContainsKey($normalized)) { throw "Duplicate asset manifest path '$normalized'." }
        $registered.Add($normalized, $hash.ToLowerInvariant())
    }
    foreach ($assetReference in $assetReferences) {
        if (-not $registered.ContainsKey($assetReference)) {
            throw "Asset reference is missing from the manifest: $assetReference"
        }
        $assetFull = Resolve-SharnouContainedPath -Root $root -RelativePath $assetReference -RequireExistingFile
        $actual = (Get-FileHash -LiteralPath $assetFull -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($actual -cne $registered[$assetReference]) {
            throw "Asset SHA-256 mismatch: $assetReference"
        }
    }
    $assetManifestBytes = [IO.File]::ReadAllBytes($manifestFull)
    $assetManifestHash = Get-SppSha256 -Bytes $assetManifestBytes
}

$document = [ordered]@{
    schema = 'sharnou-bytecode/1'
    source_schema = 'sharnou-spp-source/1'
    ide_id = 'Sharnou-IDE'
    engine_id = 'SharnouEngine'
    project_id = 'honour-war'
    source = [ordered]@{
        path = $sourceRelative
        sha256 = $sourceHash
    }
    asset_manifest_sha256 = $assetManifestHash
    commands = @($commands.ToArray())
}
$json = ConvertTo-Json -InputObject $document -Depth 16 -Compress
$json += [string][char]10
$outputFull = Resolve-SharnouContainedPath -Root $root -RelativePath $Output
$outputDirectory = Split-Path -Parent $outputFull
New-Item -ItemType Directory -Force -Path $outputDirectory | Out-Null

$stage = Join-Path $outputDirectory ('.' + [IO.Path]::GetFileName($outputFull) + '.' + [Guid]::NewGuid().ToString('N') + '.stage')
try {
    [IO.File]::WriteAllText($stage, $json, [System.Text.UTF8Encoding]::new($false, $true))
    if (Test-Path -LiteralPath $outputFull -PathType Leaf) {
        [IO.File]::Replace($stage, $outputFull, $null)
    } else {
        [IO.File]::Move($stage, $outputFull)
    }
} finally {
    if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Force -ErrorAction SilentlyContinue }
}

Write-Host ("PASS: compiled {0} SPP commands -> {1}" -f $commands.Count, $outputFull)
Write-Host ("SPP source SHA-256: " + $sourceHash)
Write-Host ("SPP source-relative path: " + $sourceRelative)
