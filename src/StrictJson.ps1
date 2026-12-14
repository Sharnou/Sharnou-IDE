# Sharnou strict UTF-8 / JSON reader for Windows PowerShell 5.1.
# Duplicate object members are rejected before the object model is created.

function Throw-SharnouJsonError {
    param([int]$Offset, [string]$Message)
    throw ("Sharnou strict JSON error at UTF-16 offset {0}: {1}" -f $Offset, $Message)
}

function Skip-SharnouJsonWhitespace {
    param([string]$Text, [ref]$Index)
    while ($Index.Value -lt $Text.Length) {
        $code = [int][char]$Text[$Index.Value]
        if ($code -eq 32 -or $code -eq 9 -or $code -eq 10 -or $code -eq 13) {
            $Index.Value++
        } else {
            break
        }
    }
}

function Read-SharnouJsonString {
    param([string]$Text, [ref]$Index)

    if ($Index.Value -ge $Text.Length -or $Text[$Index.Value] -ne '"') {
        Throw-SharnouJsonError $Index.Value 'Expected a JSON string.'
    }

    $Index.Value++
    $builder = New-Object System.Text.StringBuilder

    while ($Index.Value -lt $Text.Length) {
        $c = $Text[$Index.Value]
        $code = [int][char]$c

        if ($code -eq 34) {
            $Index.Value++
            return $builder.ToString()
        }

        if ($code -eq 92) {
            $Index.Value++
            if ($Index.Value -ge $Text.Length) {
                Throw-SharnouJsonError $Index.Value 'Incomplete string escape.'
            }

            $escape = $Text[$Index.Value]
            $Index.Value++

            switch ([string]$escape) {
                '"'  { [void]$builder.Append('"') }
                '\'  { [void]$builder.Append('\') }
                '/'  { [void]$builder.Append('/') }
                'b'  { [void]$builder.Append([char]8) }
                'f'  { [void]$builder.Append([char]12) }
                'n'  { [void]$builder.Append([char]10) }
                'r'  { [void]$builder.Append([char]13) }
                't'  { [void]$builder.Append([char]9) }
                'u'  {
                    if (($Index.Value + 4) -gt $Text.Length) {
                        Throw-SharnouJsonError $Index.Value 'Incomplete Unicode escape.'
                    }
                    $hex = $Text.Substring($Index.Value, 4)
                    if ($hex -notmatch '\A[0-9A-Fa-f]{4}\z') {
                        Throw-SharnouJsonError $Index.Value 'Malformed Unicode escape.'
                    }
                    $unit = [Convert]::ToInt32($hex, 16)
                    $Index.Value += 4

                    if ($unit -ge 0xD800 -and $unit -le 0xDBFF) {
                        if (($Index.Value + 6) -gt $Text.Length -or
                            $Text.Substring($Index.Value, 2) -cne '\u') {
                            Throw-SharnouJsonError $Index.Value 'High surrogate must be followed by an escaped low surrogate.'
                        }
                        $lowHex = $Text.Substring($Index.Value + 2, 4)
                        if ($lowHex -notmatch '\A[0-9A-Fa-f]{4}\z') {
                            Throw-SharnouJsonError ($Index.Value + 2) 'Malformed low-surrogate escape.'
                        }
                        $low = [Convert]::ToInt32($lowHex, 16)
                        if ($low -lt 0xDC00 -or $low -gt 0xDFFF) {
                            Throw-SharnouJsonError ($Index.Value + 2) 'Invalid low-surrogate code unit.'
                        }
                        [void]$builder.Append([char]$unit)
                        [void]$builder.Append([char]$low)
                        $Index.Value += 6
                    } elseif ($unit -ge 0xDC00 -and $unit -le 0xDFFF) {
                        Throw-SharnouJsonError ($Index.Value - 4) 'Unpaired low-surrogate escape.'
                    } else {
                        [void]$builder.Append([char]$unit)
                    }
                }
                default {
                    Throw-SharnouJsonError ($Index.Value - 1) ("Unsupported escape '\{0}'." -f $escape)
                }
            }
        } else {
            if ($code -lt 0x20) {
                Throw-SharnouJsonError $Index.Value 'Unescaped control character in string.'
            }

            if ([char]::IsHighSurrogate([char]$c)) {
                if (($Index.Value + 1) -ge $Text.Length -or
                    -not [char]::IsLowSurrogate([char]$Text[$Index.Value + 1])) {
                    Throw-SharnouJsonError $Index.Value 'Unpaired high surrogate in string.'
                }
                [void]$builder.Append([char]$c)
                [void]$builder.Append([char]$Text[$Index.Value + 1])
                $Index.Value += 2
            } elseif ([char]::IsLowSurrogate([char]$c)) {
                Throw-SharnouJsonError $Index.Value 'Unpaired low surrogate in string.'
            } else {
                [void]$builder.Append([char]$c)
                $Index.Value++
            }
        }

        if ($builder.Length -gt 1048576) {
            Throw-SharnouJsonError $Index.Value 'String exceeds the 1 MiB limit.'
        }
    }

    Throw-SharnouJsonError $Index.Value 'Unterminated JSON string.'
}

function Read-SharnouJsonNumber {
    param([string]$Text, [ref]$Index)

    $tail = $Text.Substring($Index.Value)
    $match = [regex]::Match(
        $tail,
        '\A-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?'
    )
    if (-not $match.Success -or $match.Length -eq 0) {
        Throw-SharnouJsonError $Index.Value 'Invalid JSON number.'
    }

    $token = $match.Value
    $Index.Value += $token.Length
    [double]$value = 0
    $styles = [Globalization.NumberStyles]::Float
    $culture = [Globalization.CultureInfo]::InvariantCulture
    if (-not [double]::TryParse($token, $styles, $culture, [ref]$value) -or
        [double]::IsNaN($value) -or [double]::IsInfinity($value)) {
        Throw-SharnouJsonError ($Index.Value - $token.Length) 'JSON number is outside the supported finite numeric range.'
    }
    return $value
}

function Read-SharnouJsonObject {
    param([string]$Text, [ref]$Index, [int]$Depth)

    $Index.Value++
    $members = [System.Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal)
    Skip-SharnouJsonWhitespace -Text $Text -Index $Index

    if ($Index.Value -lt $Text.Length -and $Text[$Index.Value] -eq '}') {
        $Index.Value++
        return ,$members
    }

    while ($true) {
        Skip-SharnouJsonWhitespace -Text $Text -Index $Index
        if ($Index.Value -ge $Text.Length -or $Text[$Index.Value] -ne '"') {
            Throw-SharnouJsonError $Index.Value 'Object member name must be a string.'
        }

        $key = Read-SharnouJsonString -Text $Text -Index $Index
        if ($members.Contains($key)) {
            Throw-SharnouJsonError $Index.Value ("Duplicate object member '{0}'." -f $key)
        }

        Skip-SharnouJsonWhitespace -Text $Text -Index $Index
        if ($Index.Value -ge $Text.Length -or $Text[$Index.Value] -ne ':') {
            Throw-SharnouJsonError $Index.Value 'Expected colon after object member name.'
        }
        $Index.Value++

        $memberValue = Read-SharnouJsonValue -Text $Text -Index $Index -Depth ($Depth + 1)
        $members.Add($key, $memberValue)

        Skip-SharnouJsonWhitespace -Text $Text -Index $Index
        if ($Index.Value -ge $Text.Length) {
            Throw-SharnouJsonError $Index.Value 'Unterminated JSON object.'
        }

        if ($Text[$Index.Value] -eq '}') {
            $Index.Value++
            return ,$members
        }
        if ($Text[$Index.Value] -ne ',') {
            Throw-SharnouJsonError $Index.Value 'Expected comma or closing brace in object.'
        }
        $Index.Value++
        Skip-SharnouJsonWhitespace -Text $Text -Index $Index
        if ($Index.Value -lt $Text.Length -and $Text[$Index.Value] -eq '}') {
            Throw-SharnouJsonError $Index.Value 'Trailing comma in JSON object.'
        }
    }
}

function Read-SharnouJsonArray {
    param([string]$Text, [ref]$Index, [int]$Depth)

    $Index.Value++
    $items = New-Object System.Collections.ArrayList
    Skip-SharnouJsonWhitespace -Text $Text -Index $Index

    if ($Index.Value -lt $Text.Length -and $Text[$Index.Value] -eq ']') {
        $Index.Value++
        return ,$items.ToArray()
    }

    while ($true) {
        $item = Read-SharnouJsonValue -Text $Text -Index $Index -Depth ($Depth + 1)
        [void]$items.Add($item)

        Skip-SharnouJsonWhitespace -Text $Text -Index $Index
        if ($Index.Value -ge $Text.Length) {
            Throw-SharnouJsonError $Index.Value 'Unterminated JSON array.'
        }

        if ($Text[$Index.Value] -eq ']') {
            $Index.Value++
            return ,$items.ToArray()
        }
        if ($Text[$Index.Value] -ne ',') {
            Throw-SharnouJsonError $Index.Value 'Expected comma or closing bracket in array.'
        }
        $Index.Value++
        Skip-SharnouJsonWhitespace -Text $Text -Index $Index
        if ($Index.Value -lt $Text.Length -and $Text[$Index.Value] -eq ']') {
            Throw-SharnouJsonError $Index.Value 'Trailing comma in JSON array.'
        }
    }
}

function Read-SharnouJsonValue {
    param([string]$Text, [ref]$Index, [int]$Depth)

    if ($Depth -gt 64) {
        Throw-SharnouJsonError $Index.Value 'Maximum JSON nesting depth of 64 exceeded.'
    }

    Skip-SharnouJsonWhitespace -Text $Text -Index $Index
    if ($Index.Value -ge $Text.Length) {
        Throw-SharnouJsonError $Index.Value 'Unexpected end of JSON input.'
    }

    $c = $Text[$Index.Value]
    switch ([string]$c) {
        '{' { $value = Read-SharnouJsonObject -Text $Text -Index $Index -Depth $Depth; return ,$value }
        '[' { $value = Read-SharnouJsonArray -Text $Text -Index $Index -Depth $Depth; return ,$value }
        '"' { $value = Read-SharnouJsonString -Text $Text -Index $Index; return $value }
        't' {
            if (($Index.Value + 4) -gt $Text.Length -or
                $Text.Substring($Index.Value, 4) -cne 'true') {
                Throw-SharnouJsonError $Index.Value 'Invalid JSON literal.'
            }
            $Index.Value += 4
            return $true
        }
        'f' {
            if (($Index.Value + 5) -gt $Text.Length -or
                $Text.Substring($Index.Value, 5) -cne 'false') {
                Throw-SharnouJsonError $Index.Value 'Invalid JSON literal.'
            }
            $Index.Value += 5
            return $false
        }
        'n' {
            if (($Index.Value + 4) -gt $Text.Length -or
                $Text.Substring($Index.Value, 4) -cne 'null') {
                Throw-SharnouJsonError $Index.Value 'Invalid JSON literal.'
            }
            $Index.Value += 4
            return $null
        }
        default {
            if ($c -eq '-' -or ($c -ge '0' -and $c -le '9')) {
                return (Read-SharnouJsonNumber -Text $Text -Index $Index)
            }
            Throw-SharnouJsonError $Index.Value 'Unexpected token; comments and non-JSON values are not accepted.'
        }
    }
}

function ConvertFrom-SharnouStrictJson {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Text,
        [int]$MaximumCharacters = 4194304
    )

    if ($Text.Length -gt $MaximumCharacters) {
        throw ("Sharnou strict JSON input exceeds {0} characters." -f $MaximumCharacters)
    }
    if ($Text.Length -gt 0 -and [int][char]$Text[0] -eq 0xFEFF) {
        throw 'UTF-8 BOM is not permitted.'
    }

    $index = 0
    $root = Read-SharnouJsonValue -Text $Text -Index ([ref]$index) -Depth 0
    Skip-SharnouJsonWhitespace -Text $Text -Index ([ref]$index)
    if ($index -ne $Text.Length) {
        Throw-SharnouJsonError $index 'Trailing data after the JSON value.'
    }
    if ($root -isnot [System.Collections.IDictionary]) {
        throw 'Sharnou project JSON root must be an object.'
    }
    return ,$root
}

function Read-SharnouStrictJsonFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$LiteralPath,
        [long]$MaximumBytes = 4194304
    )

    $fullPath = [IO.Path]::GetFullPath($LiteralPath)
    $info = Get-Item -LiteralPath $fullPath -ErrorAction Stop
    if ($info.PSIsContainer) {
        throw "JSON input is not a file: $fullPath"
    }
    if ($info.Length -gt $MaximumBytes) {
        throw ("JSON file exceeds the {0}-byte limit: {1}" -f $MaximumBytes, $fullPath)
    }

    $bytes = [IO.File]::ReadAllBytes($fullPath)
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
        throw "UTF-8 BOM is not permitted: $fullPath"
    }
    if ($bytes.Length -ge 2 -and
        (($bytes[0] -eq 0xFF -and $bytes[1] -eq 0xFE) -or
         ($bytes[0] -eq 0xFE -and $bytes[1] -eq 0xFF))) {
        throw "Only UTF-8 JSON is accepted: $fullPath"
    }

    try {
        $encoding = [System.Text.UTF8Encoding]::new($false, $true)
        $text = $encoding.GetString($bytes)
    } catch {
        throw ("Invalid UTF-8 in JSON file '{0}': {1}" -f $fullPath, $_.Exception.Message)
    }

    return (ConvertFrom-SharnouStrictJson -Text $text -MaximumCharacters ([int]$MaximumBytes))
}

function Test-SharnouRelativePath {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
    if ($Path.StartsWith('/') -or $Path.StartsWith('\')) { return $false }
    if ($Path -match '\A[A-Za-z]:') { return $false }
    if ($Path -match '^[A-Za-z][A-Za-z0-9+.-]*://') { return $false }
    if ($Path -match '(?i)%2e|%2f|%5c') { return $false }

    $normalized = $Path.Replace('\', '/')
    $segments = $normalized.Split('/')
    foreach ($segment in $segments) {
        if ($segment.Length -eq 0 -or $segment -ceq '.' -or $segment -ceq '..') {
            return $false
        }
    }
    return $true
}

function Resolve-SharnouContainedPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [Parameter(Mandatory = $true)][string]$RelativePath,
        [switch]$RequireExistingFile
    )

    if (-not (Test-SharnouRelativePath -Path $RelativePath)) {
        throw "Unsafe or non-relative project path: $RelativePath"
    }

    $rootFull = [IO.Path]::GetFullPath($Root)
    $relative = $RelativePath.Replace('/', [IO.Path]::DirectorySeparatorChar).Replace('\', [IO.Path]::DirectorySeparatorChar)
    $candidate = [IO.Path]::GetFullPath((Join-Path $rootFull $relative))
    $rootPrefix = $rootFull.TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
    if (-not $candidate.StartsWith($rootPrefix, [StringComparison]::OrdinalIgnoreCase)) {
        throw "Project path escapes its root: $RelativePath"
    }

    $cursor = $rootFull
    $parts = $relative.Split([IO.Path]::DirectorySeparatorChar)
    for ($i = 0; $i -lt $parts.Length; $i++) {
        $cursor = Join-Path $cursor $parts[$i]
        if (Test-Path -LiteralPath $cursor) {
            $item = Get-Item -LiteralPath $cursor -Force
            if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
                throw "Project path traverses a reparse point: $RelativePath"
            }
        } elseif ($RequireExistingFile) {
            throw "Referenced project file is missing: $RelativePath"
        }
    }

    if ($RequireExistingFile -and -not (Test-Path -LiteralPath $candidate -PathType Leaf)) {
        throw "Referenced project file is missing: $RelativePath"
    }
    return $candidate
}
