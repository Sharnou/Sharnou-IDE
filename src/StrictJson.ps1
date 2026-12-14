Set-StrictMode -Version Latest

function Throw-SharnouJsonError {
    param(
        [Parameter(Mandatory = $true)][object] $State,
        [Parameter(Mandatory = $true)][string] $Message
    )
    $path = [string]$State.Path
    $offset = [int]$State.Index
    throw ("Strict JSON error in '{0}' at character offset {1}: {2}" -f $path, $offset, $Message)
}

function Skip-SharnouJsonWhitespace {
    param([Parameter(Mandatory = $true)][object] $State)

    while ($State.Index -lt $State.Text.Length) {
        $ch = [char]$State.Text[$State.Index]
        if ($ch -eq [char]0x20 -or $ch -eq [char]0x09 -or $ch -eq [char]0x0A -or $ch -eq [char]0x0D) {
            $State.Index = [int]$State.Index + 1
        } else {
            break
        }
    }
}

function Read-SharnouJsonHexCodeUnit {
    param([Parameter(Mandatory = $true)][object] $State)

    if (($State.Index + 4) -gt $State.Text.Length) {
        Throw-SharnouJsonError -State $State -Message "Incomplete Unicode escape; expected four hexadecimal digits."
    }

    $hex = $State.Text.Substring($State.Index, 4)
    if ($hex -cnotmatch '^[0-9A-Fa-f]{4}$') {
        Throw-SharnouJsonError -State $State -Message "Malformed Unicode escape."
    }

    $State.Index = [int]$State.Index + 4
    return [char][Convert]::ToInt32($hex, 16)
}

function Read-SharnouJsonString {
    param([Parameter(Mandatory = $true)][object] $State)

    if ($State.Index -ge $State.Text.Length -or [char]$State.Text[$State.Index] -ne '"') {
        Throw-SharnouJsonError -State $State -Message "Expected a JSON string."
    }

    $State.Index = [int]$State.Index + 1
    $builder = New-Object System.Text.StringBuilder

    while ($State.Index -lt $State.Text.Length) {
        $ch = [char]$State.Text[$State.Index]
        $State.Index = [int]$State.Index + 1

        if ($ch -eq '"') {
            return $builder.ToString()
        }

        if ($ch -eq '\') {
            if ($State.Index -ge $State.Text.Length) {
                Throw-SharnouJsonError -State $State -Message "Incomplete string escape."
            }

            $escape = [char]$State.Text[$State.Index]
            $State.Index = [int]$State.Index + 1

            switch -CaseSensitive ([string]$escape) {
                '"' { [void]$builder.Append('"') }
                '\' { [void]$builder.Append('\') }
                '/' { [void]$builder.Append('/') }
                'b' { [void]$builder.Append([char]0x08) }
                'f' { [void]$builder.Append([char]0x0C) }
                'n' { [void]$builder.Append([char]0x0A) }
                'r' { [void]$builder.Append([char]0x0D) }
                't' { [void]$builder.Append([char]0x09) }
                'u' {
                    $unit = Read-SharnouJsonHexCodeUnit -State $State
                    if ([char]::IsHighSurrogate($unit)) {
                        if (($State.Index + 6) -gt $State.Text.Length -or
                            [char]$State.Text[$State.Index] -ne '\' -or
                            [char]$State.Text[$State.Index + 1] -ne 'u') {
                            Throw-SharnouJsonError -State $State -Message "A high surrogate must be followed by a low-surrogate Unicode escape."
                        }
                        $State.Index = [int]$State.Index + 2
                        $low = Read-SharnouJsonHexCodeUnit -State $State
                        if (-not [char]::IsLowSurrogate($low)) {
                            Throw-SharnouJsonError -State $State -Message "Invalid low surrogate in Unicode escape."
                        }
                        [void]$builder.Append($unit)
                        [void]$builder.Append($low)
                    } elseif ([char]::IsLowSurrogate($unit)) {
                        Throw-SharnouJsonError -State $State -Message "A low surrogate cannot appear without a preceding high surrogate."
                    } else {
                        [void]$builder.Append($unit)
                    }
                }
                default {
                    Throw-SharnouJsonError -State $State -Message ("Unsupported string escape '\{0}'." -f $escape)
                }
            }
            continue
        }

        if ([int]$ch -lt 0x20) {
            Throw-SharnouJsonError -State $State -Message "Unescaped control character in JSON string."
        }

        if ([char]::IsHighSurrogate($ch)) {
            if ($State.Index -ge $State.Text.Length -or -not [char]::IsLowSurrogate([char]$State.Text[$State.Index])) {
                Throw-SharnouJsonError -State $State -Message "Unpaired high surrogate in JSON string."
            }
            [void]$builder.Append($ch)
            [void]$builder.Append([char]$State.Text[$State.Index])
            $State.Index = [int]$State.Index + 1
            continue
        }

        if ([char]::IsLowSurrogate($ch)) {
            Throw-SharnouJsonError -State $State -Message "Unpaired low surrogate in JSON string."
        }

        [void]$builder.Append($ch)
    }

    Throw-SharnouJsonError -State $State -Message "Unterminated JSON string."
}


function Test-SharnouJsonAsciiDigit {
    param([Parameter(Mandatory = $true)][char] $Character)
    $code = [int]$Character
    return ($code -ge 48 -and $code -le 57)
}

function Read-SharnouJsonNumber {
    param([Parameter(Mandatory = $true)][object] $State)

    $start = [int]$State.Index
    if ([char]$State.Text[$State.Index] -eq '-') {
        $State.Index = [int]$State.Index + 1
        if ($State.Index -ge $State.Text.Length) {
            Throw-SharnouJsonError -State $State -Message "Incomplete number."
        }
    }

    if ([char]$State.Text[$State.Index] -eq '0') {
        $State.Index = [int]$State.Index + 1
        if ($State.Index -lt $State.Text.Length -and (Test-SharnouJsonAsciiDigit -Character ([char]$State.Text[$State.Index]))) {
            Throw-SharnouJsonError -State $State -Message "Leading zero in JSON number."
        }
    } elseif ([int][char]$State.Text[$State.Index] -ge 49 -and [int][char]$State.Text[$State.Index] -le 57) {
        while ($State.Index -lt $State.Text.Length -and (Test-SharnouJsonAsciiDigit -Character ([char]$State.Text[$State.Index]))) {
            $State.Index = [int]$State.Index + 1
        }
    } else {
        Throw-SharnouJsonError -State $State -Message "Invalid integer component."
    }

    if ($State.Index -lt $State.Text.Length -and [char]$State.Text[$State.Index] -eq '.') {
        $State.Index = [int]$State.Index + 1
        if ($State.Index -ge $State.Text.Length -or -not (Test-SharnouJsonAsciiDigit -Character ([char]$State.Text[$State.Index]))) {
            Throw-SharnouJsonError -State $State -Message "Fractional component must contain at least one digit."
        }
        while ($State.Index -lt $State.Text.Length -and (Test-SharnouJsonAsciiDigit -Character ([char]$State.Text[$State.Index]))) {
            $State.Index = [int]$State.Index + 1
        }
    }

    if ($State.Index -lt $State.Text.Length -and
        ([char]$State.Text[$State.Index] -eq 'e' -or [char]$State.Text[$State.Index] -eq 'E')) {
        $State.Index = [int]$State.Index + 1
        if ($State.Index -lt $State.Text.Length -and
            ([char]$State.Text[$State.Index] -eq '+' -or [char]$State.Text[$State.Index] -eq '-')) {
            $State.Index = [int]$State.Index + 1
        }
        if ($State.Index -ge $State.Text.Length -or -not (Test-SharnouJsonAsciiDigit -Character ([char]$State.Text[$State.Index]))) {
            Throw-SharnouJsonError -State $State -Message "Exponent must contain at least one digit."
        }
        while ($State.Index -lt $State.Text.Length -and (Test-SharnouJsonAsciiDigit -Character ([char]$State.Text[$State.Index]))) {
            $State.Index = [int]$State.Index + 1
        }
    }

    $lexeme = $State.Text.Substring($start, [int]$State.Index - $start)
    [double]$number = 0
    $styles = [Globalization.NumberStyles]::Float
    $culture = [Globalization.CultureInfo]::InvariantCulture
    if (-not [double]::TryParse($lexeme, $styles, $culture, [ref]$number) -or
        [double]::IsNaN($number) -or [double]::IsInfinity($number)) {
        Throw-SharnouJsonError -State $State -Message "Number is outside the supported finite numeric range."
    }

    return $number
}

function Read-SharnouJsonArray {
    param(
        [Parameter(Mandatory = $true)][object] $State,
        [Parameter(Mandatory = $true)][int] $Depth
    )

    if ($Depth -gt $State.MaximumDepth) {
        Throw-SharnouJsonError -State $State -Message "Maximum JSON nesting depth exceeded."
    }

    $State.Index = [int]$State.Index + 1
    $items = New-Object 'System.Collections.Generic.List[object]'
    Skip-SharnouJsonWhitespace -State $State

    if ($State.Index -lt $State.Text.Length -and [char]$State.Text[$State.Index] -eq ']') {
        $State.Index = [int]$State.Index + 1
        return ,$items.ToArray()
    }

    while ($true) {
        $value = Read-SharnouJsonValue -State $State -Depth ($Depth + 1)
        $items.Add($value)
        Skip-SharnouJsonWhitespace -State $State

        if ($State.Index -ge $State.Text.Length) {
            Throw-SharnouJsonError -State $State -Message "Unterminated JSON array."
        }

        $ch = [char]$State.Text[$State.Index]
        if ($ch -eq ']') {
            $State.Index = [int]$State.Index + 1
            break
        }
        if ($ch -ne ',') {
            Throw-SharnouJsonError -State $State -Message "Expected ',' or ']' in JSON array."
        }

        $State.Index = [int]$State.Index + 1
        Skip-SharnouJsonWhitespace -State $State
    }

    return ,$items.ToArray()
}

function Read-SharnouJsonObject {
    param(
        [Parameter(Mandatory = $true)][object] $State,
        [Parameter(Mandatory = $true)][int] $Depth
    )

    if ($Depth -gt $State.MaximumDepth) {
        Throw-SharnouJsonError -State $State -Message "Maximum JSON nesting depth exceeded."
    }

    $State.Index = [int]$State.Index + 1
    $members = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::Ordinal)
    Skip-SharnouJsonWhitespace -State $State

    if ($State.Index -lt $State.Text.Length -and [char]$State.Text[$State.Index] -eq '}') {
        $State.Index = [int]$State.Index + 1
        return ,$members
    }

    while ($true) {
        if ($State.Index -ge $State.Text.Length -or [char]$State.Text[$State.Index] -ne '"') {
            Throw-SharnouJsonError -State $State -Message "Expected a quoted object member name."
        }

        $name = Read-SharnouJsonString -State $State
        if ($members.ContainsKey($name)) {
            Throw-SharnouJsonError -State $State -Message ("Duplicate object member '{0}'." -f $name)
        }

        Skip-SharnouJsonWhitespace -State $State
        if ($State.Index -ge $State.Text.Length -or [char]$State.Text[$State.Index] -ne ':') {
            Throw-SharnouJsonError -State $State -Message "Expected ':' after object member name."
        }
        $State.Index = [int]$State.Index + 1

        $value = Read-SharnouJsonValue -State $State -Depth ($Depth + 1)
        $members.Add($name, $value)
        Skip-SharnouJsonWhitespace -State $State

        if ($State.Index -ge $State.Text.Length) {
            Throw-SharnouJsonError -State $State -Message "Unterminated JSON object."
        }

        $ch = [char]$State.Text[$State.Index]
        if ($ch -eq '}') {
            $State.Index = [int]$State.Index + 1
            break
        }
        if ($ch -ne ',') {
            Throw-SharnouJsonError -State $State -Message "Expected ',' or '}' in JSON object."
        }

        $State.Index = [int]$State.Index + 1
        Skip-SharnouJsonWhitespace -State $State
    }

    return ,$members
}

function Read-SharnouJsonValue {
    param(
        [Parameter(Mandatory = $true)][object] $State,
        [Parameter(Mandatory = $true)][int] $Depth
    )

    if ($Depth -gt $State.MaximumDepth) {
        Throw-SharnouJsonError -State $State -Message "Maximum JSON nesting depth exceeded."
    }

    Skip-SharnouJsonWhitespace -State $State
    if ($State.Index -ge $State.Text.Length) {
        Throw-SharnouJsonError -State $State -Message "Expected a JSON value."
    }

    $ch = [char]$State.Text[$State.Index]
    if ($ch -eq '{') {
        $value = Read-SharnouJsonObject -State $State -Depth $Depth
        return ,$value
    }
    if ($ch -eq '[') {
        $value = Read-SharnouJsonArray -State $State -Depth $Depth
        return ,$value
    }
    if ($ch -eq '"') {
        return (Read-SharnouJsonString -State $State)
    }
    if ($ch -eq '-' -or (Test-SharnouJsonAsciiDigit -Character $ch)) {
        return (Read-SharnouJsonNumber -State $State)
    }

    foreach ($literal in @(
        @{ Text = 'true'; Value = $true },
        @{ Text = 'false'; Value = $false },
        @{ Text = 'null'; Value = $null }
    )) {
        $word = [string]$literal.Text
        if (($State.Index + $word.Length) -le $State.Text.Length -and
            [string]::Compare($State.Text, $State.Index, $word, 0, $word.Length, [StringComparison]::Ordinal) -eq 0) {
            $State.Index = [int]$State.Index + $word.Length
            if ($word -ceq 'true') { return $true }
            if ($word -ceq 'false') { return $false }
            return $null
        }
    }

    Throw-SharnouJsonError -State $State -Message "Unexpected token; expected object, array, string, number, true, false or null."
}

function Read-SharnouStrictJson {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string] $Path,
        [int] $MaximumBytes = 16777216,
        [int] $MaximumDepth = 64,
        [switch] $RequireObjectRoot
    )

    if ($MaximumBytes -le 0 -or $MaximumDepth -lt 1) {
        throw "Strict JSON limits must be positive."
    }
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Strict JSON file does not exist: $Path"
    }

    [byte[]]$bytes = [System.IO.File]::ReadAllBytes($Path)
    if ($bytes.Length -gt $MaximumBytes) {
        throw "Strict JSON input exceeds the $MaximumBytes byte limit: $Path"
    }
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
        throw "Strict JSON rejects a UTF-8 BOM: $Path"
    }

    $utf8 = [System.Text.UTF8Encoding]::new($false, $true)
    try {
        $text = $utf8.GetString($bytes)
    } catch {
        throw "Strict JSON input is not valid UTF-8: $Path"
    }

    $state = [pscustomobject]@{
        Path = [IO.Path]::GetFullPath($Path)
        Text = $text
        Index = 0
        MaximumDepth = $MaximumDepth
    }

    $document = Read-SharnouJsonValue -State $state -Depth 0
    Skip-SharnouJsonWhitespace -State $state
    if ($state.Index -ne $state.Text.Length) {
        Throw-SharnouJsonError -State $state -Message "Unexpected trailing data after the JSON value."
    }

    if ($RequireObjectRoot -and -not ($document -is [System.Collections.IDictionary])) {
        throw "Strict JSON root must be an object: $Path"
    }

    return ,$document
}

function ConvertTo-SharnouDeterministicJson {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][object] $InputObject)

    $json = ConvertTo-Json -InputObject $InputObject -Depth 64
    $normalized = $json.Replace(([string][char]13 + [string][char]10), [string][char]10)
    $normalized = $normalized.TrimEnd([char[]]@([char]10, [char]13))
    return $normalized + [string][char]10
}
