Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Focused, fail-closed JSON Schema Draft 2020-12 evaluator.
# It implements every validation keyword used by Sharnou's checked-in schema
# contracts; unsupported keywords are rejected rather than silently ignored.
$script:SharnouSchemaDialect = 'https://json-schema.org/draft/2020-12/schema'
$script:SharnouSchemaKeywords = @(
    '$schema','$id','$defs','title','description','type','required',
    'additionalProperties','properties','const','pattern','minLength',
    'maxLength','minItems','maxItems','uniqueItems','items','$ref',
    'allOf','if','then','oneOf','minimum'
)

function Resolve-SharnouSchemaPointer {
    param([Parameter(Mandatory=$true)]$Root,[Parameter(Mandatory=$true)][string]$Reference)
    if (-not $Reference.StartsWith('#/',[StringComparison]::Ordinal)) {
        throw ("Only local JSON Pointers are supported by this contract evaluator: {0}" -f $Reference)
    }
    $current = $Root
    foreach ($raw in $Reference.Substring(2).Split('/')) {
        $segment = $raw.Replace('~1','/').Replace('~0','~')
        if ($current -is [System.Collections.IDictionary]) {
            if (-not $current.ContainsKey($segment)) { throw ("Unresolved schema reference: {0}" -f $Reference) }
            $current = $current[$segment]
        } elseif ($current -is [array]) {
            [int]$index = 0
            if (-not [int]::TryParse($segment,[ref]$index) -or $index -lt 0 -or $index -ge $current.Count) {
                throw ("Unresolved schema array reference: {0}" -f $Reference)
            }
            $current = $current[$index]
        } else {
            throw ("Schema reference does not address a container: {0}" -f $Reference)
        }
    }
    return $current
}

function Assert-SharnouSchema2020Definition {
    param([Parameter(Mandatory=$true)]$Schema,[Parameter(Mandatory=$true)]$Root,[int]$Depth=0,[string]$Location='$')
    if ($Depth -gt 64) { throw 'Schema definition nesting exceeds 64.' }
    if ($Schema -isnot [System.Collections.IDictionary]) { throw ("Schema node at {0} must be an object." -f $Location) }
    foreach ($key in $Schema.Keys) {
        if ($script:SharnouSchemaKeywords -cnotcontains [string]$key) {
            throw ("Unsupported JSON Schema keyword '{0}' at {1}; evaluator fails closed." -f $key,$Location)
        }
    }
    if ($Schema.ContainsKey('$schema') -and $Schema['$schema'] -cne $script:SharnouSchemaDialect) {
        throw ("Schema dialect mismatch at {0}." -f $Location)
    }
    if ($Schema.ContainsKey('type')) {
        $types = @('object','array','string','boolean','integer','number','null')
        if ($types -cnotcontains [string]$Schema.type) { throw ("Unsupported JSON Schema type at {0}." -f $Location) }
    }
    if ($Schema.ContainsKey('required')) {
        if ($Schema.required -isnot [array]) { throw ("required at {0} must be an array." -f $Location) }
        $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach ($name in $Schema.required) {
            if ($name -isnot [string] -or [string]::IsNullOrEmpty($name) -or -not $seen.Add([string]$name)) {
                throw ("required at {0} has an invalid or duplicate member." -f $Location)
            }
        }
    }
    if ($Schema.ContainsKey('pattern')) {
        try { [void][regex]::new([string]$Schema.pattern,[Text.RegularExpressions.RegexOptions]::CultureInvariant) }
        catch { throw ("Invalid regular expression at {0}: {1}" -f $Location,$_.Exception.Message) }
    }
    if ($Schema.ContainsKey('$ref')) { [void](Resolve-SharnouSchemaPointer -Root $Root -Reference ([string]$Schema['$ref'])) }
    if ($Schema.ContainsKey('$defs')) {
        if ($Schema['$defs'] -isnot [System.Collections.IDictionary]) { throw ('$defs at {0} must be an object.' -f $Location) }
        foreach ($key in $Schema['$defs'].Keys) { Assert-SharnouSchema2020Definition -Schema $Schema['$defs'][$key] -Root $Root -Depth ($Depth+1) -Location ($Location + '/$defs/' + $key) }
    }
    if ($Schema.ContainsKey('properties')) {
        if ($Schema.properties -isnot [System.Collections.IDictionary]) { throw ('properties at {0} must be an object.' -f $Location) }
        foreach ($key in $Schema.properties.Keys) { Assert-SharnouSchema2020Definition -Schema $Schema.properties[$key] -Root $Root -Depth ($Depth+1) -Location ($Location + '/properties/' + $key) }
    }
    if ($Schema.ContainsKey('items')) { Assert-SharnouSchema2020Definition -Schema $Schema.items -Root $Root -Depth ($Depth+1) -Location ($Location + '/items') }
    if ($Schema.ContainsKey('additionalProperties') -and $Schema.additionalProperties -isnot [bool]) {
        Assert-SharnouSchema2020Definition -Schema $Schema.additionalProperties -Root $Root -Depth ($Depth+1) -Location ($Location + '/additionalProperties')
    }
    foreach ($keyword in @('allOf','oneOf')) {
        if ($Schema.ContainsKey($keyword)) {
            if ($Schema[$keyword] -isnot [array] -or $Schema[$keyword].Count -eq 0) { throw ("{0} at {1} must be a non-empty array." -f $keyword,$Location) }
            for ($i=0; $i -lt $Schema[$keyword].Count; $i++) {
                Assert-SharnouSchema2020Definition -Schema $Schema[$keyword][$i] -Root $Root -Depth ($Depth+1) -Location ($Location + '/' + $keyword + '/' + $i)
            }
        }
    }
    foreach ($keyword in @('if','then')) {
        if ($Schema.ContainsKey($keyword)) { Assert-SharnouSchema2020Definition -Schema $Schema[$keyword] -Root $Root -Depth ($Depth+1) -Location ($Location + '/' + $keyword) }
    }
}

function Test-SharnouSchemaType {
    param($Value,[string]$Type)
    switch -CaseSensitive ($Type) {
        'object' { return ($Value -is [System.Collections.IDictionary]) }
        'array' { return ($Value -is [array]) }
        'string' { return ($Value -is [string]) }
        'boolean' { return ($Value -is [bool]) }
        'integer' {
            if ($Value -is [decimal]) { return ([decimal]::Truncate($Value) -eq $Value) }
            if ($Value -is [int] -or $Value -is [long]) { return $true }
            return $false
        }
        'number' { return ($Value -is [decimal] -or $Value -is [double] -or $Value -is [int] -or $Value -is [long]) }
        'null' { return ($null -eq $Value) }
        default { return $false }
    }
}

function Get-SharnouSchemaComparable {
    param($Value)
    if ($null -eq $Value) { return 'null' }
    if ($Value -is [string]) { return 's:' + $Value }
    if ($Value -is [bool]) { return ('b:' + $Value.ToString().ToLowerInvariant()) }
    if ($Value -is [decimal] -or $Value -is [int] -or $Value -is [long] -or $Value -is [double]) {
        return 'n:' + ([convert]::ToString($Value,[Globalization.CultureInfo]::InvariantCulture))
    }
    return 'j:' + (ConvertTo-Json -InputObject $Value -Depth 64 -Compress)
}

function Get-SharnouSchemaInstanceErrors {
    param(
        $Instance,
        [Parameter(Mandatory=$true)]$Schema,
        [Parameter(Mandatory=$true)]$RootSchema,
        [string]$InstancePath='$',
        [int]$Depth=0
    )
    $errors = [System.Collections.Generic.List[string]]::new()
    if ($Depth -gt 64) { $errors.Add("${InstancePath}: schema evaluation depth exceeded."); return $errors.ToArray() }

    if ($Schema.ContainsKey('$ref')) {
        $target = Resolve-SharnouSchemaPointer -Root $RootSchema -Reference ([string]$Schema['$ref'])
        foreach ($err in (Get-SharnouSchemaInstanceErrors -Instance $Instance -Schema $target -RootSchema $RootSchema -InstancePath $InstancePath -Depth ($Depth+1))) { $errors.Add($err) }
    }
    if ($Schema.ContainsKey('type') -and -not (Test-SharnouSchemaType -Value $Instance -Type ([string]$Schema.type))) {
        $errors.Add(('{0} must be type {1}.' -f $InstancePath,$Schema.type))
        return $errors.ToArray()
    }
    if ($Schema.ContainsKey('const')) {
        $expected = Get-SharnouSchemaComparable $Schema['const']
        $actual = Get-SharnouSchemaComparable $Instance
        if ($actual -cne $expected) { $errors.Add(('{0} must equal its schema const.' -f $InstancePath)) }
    }

    if ($Schema.ContainsKey('required') -and $Instance -is [System.Collections.IDictionary]) {
        foreach ($name in $Schema.required) {
            if (-not $Instance.ContainsKey([string]$name)) { $errors.Add(('{0} is missing required property {1}.' -f $InstancePath,$name)) }
        }
    }
    if ($Schema.ContainsKey('properties') -and $Instance -is [System.Collections.IDictionary]) {
        foreach ($name in $Schema.properties.Keys) {
            if ($Instance.ContainsKey([string]$name)) {
                foreach ($err in (Get-SharnouSchemaInstanceErrors -Instance $Instance[$name] -Schema $Schema.properties[$name] -RootSchema $RootSchema -InstancePath ($InstancePath + '.' + $name) -Depth ($Depth+1))) { $errors.Add($err) }
            }
        }
    }
    if ($Schema.ContainsKey('additionalProperties') -and $Instance -is [System.Collections.IDictionary]) {
        $known = @()
        if ($Schema.ContainsKey('properties')) { $known = @($Schema.properties.Keys) }
        foreach ($name in $Instance.Keys) {
            if ($known -cnotcontains [string]$name) {
                if ($Schema.additionalProperties -is [bool]) {
                    if (-not $Schema.additionalProperties) { $errors.Add(('{0}.{1} is not an allowed property.' -f $InstancePath,$name)) }
                } else {
                    foreach ($err in (Get-SharnouSchemaInstanceErrors -Instance $Instance[$name] -Schema $Schema.additionalProperties -RootSchema $RootSchema -InstancePath ($InstancePath + '.' + $name) -Depth ($Depth+1))) { $errors.Add($err) }
                }
            }
        }
    }
    if ($Schema.ContainsKey('items') -and $Instance -is [array]) {
        for ($i=0; $i -lt $Instance.Count; $i++) {
            foreach ($err in (Get-SharnouSchemaInstanceErrors -Instance $Instance[$i] -Schema $Schema.items -RootSchema $RootSchema -InstancePath ($InstancePath + '[' + $i + ']') -Depth ($Depth+1))) { $errors.Add($err) }
        }
    }
    if ($Schema.ContainsKey('minLength') -and $Instance -is [string] -and $Instance.Length -lt [int]$Schema.minLength) { $errors.Add(('{0} is shorter than minLength.' -f $InstancePath)) }
    if ($Schema.ContainsKey('maxLength') -and $Instance -is [string] -and $Instance.Length -gt [int]$Schema.maxLength) { $errors.Add(('{0} exceeds maxLength.' -f $InstancePath)) }
    if ($Schema.ContainsKey('pattern') -and $Instance -is [string]) {
        if (-not [regex]::IsMatch($Instance,[string]$Schema.pattern,[Text.RegularExpressions.RegexOptions]::CultureInvariant)) { $errors.Add(('{0} does not match its pattern.' -f $InstancePath)) }
    }
    if ($Schema.ContainsKey('minItems') -and $Instance -is [array] -and $Instance.Count -lt [int]$Schema.minItems) { $errors.Add(('{0} has fewer than minItems.' -f $InstancePath)) }
    if ($Schema.ContainsKey('maxItems') -and $Instance -is [array] -and $Instance.Count -gt [int]$Schema.maxItems) { $errors.Add(('{0} exceeds maxItems.' -f $InstancePath)) }
    if ($Schema.ContainsKey('uniqueItems') -and $Schema.uniqueItems -and $Instance -is [array]) {
        $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach ($item in $Instance) {
            if (-not $seen.Add((Get-SharnouSchemaComparable $item))) { $errors.Add(('{0} contains duplicate array items.' -f $InstancePath)); break }
        }
    }
    if ($Schema.ContainsKey('minimum') -and (Test-SharnouSchemaType -Value $Instance -Type 'number') -and [decimal]$Instance -lt [decimal]$Schema.minimum) { $errors.Add(('{0} is below minimum.' -f $InstancePath)) }

    if ($Schema.ContainsKey('allOf')) {
        foreach ($child in $Schema['allOf']) {
            foreach ($err in (Get-SharnouSchemaInstanceErrors -Instance $Instance -Schema $child -RootSchema $RootSchema -InstancePath $InstancePath -Depth ($Depth+1))) { $errors.Add($err) }
        }
    }
    if ($Schema.ContainsKey('if')) {
        $ifErrors = @(Get-SharnouSchemaInstanceErrors -Instance $Instance -Schema $Schema['if'] -RootSchema $RootSchema -InstancePath $InstancePath -Depth ($Depth+1))
        if ($ifErrors.Count -eq 0 -and $Schema.ContainsKey('then')) {
            foreach ($err in (Get-SharnouSchemaInstanceErrors -Instance $Instance -Schema $Schema['then'] -RootSchema $RootSchema -InstancePath $InstancePath -Depth ($Depth+1))) { $errors.Add($err) }
        }
    }
    if ($Schema.ContainsKey('oneOf')) {
        $validCount = 0
        foreach ($child in $Schema['oneOf']) {
            $branchErrors = @(Get-SharnouSchemaInstanceErrors -Instance $Instance -Schema $child -RootSchema $RootSchema -InstancePath $InstancePath -Depth ($Depth+1))
            if ($branchErrors.Count -eq 0) { $validCount++ }
        }
        if ($validCount -ne 1) { $errors.Add(('{0} must match exactly one oneOf branch; matched {1}.' -f $InstancePath,$validCount)) }
    }
    return $errors.ToArray()
}

function Test-SharnouJsonSchema2020 {
    param([Parameter(Mandatory=$true)]$Instance,[Parameter(Mandatory=$true)]$Schema)
    if ($Schema -isnot [System.Collections.IDictionary] -or $Schema['$schema'] -cne $script:SharnouSchemaDialect) {
        throw 'Schema root must declare JSON Schema Draft 2020-12.'
    }
    Assert-SharnouSchema2020Definition -Schema $Schema -Root $Schema
    return (Get-SharnouSchemaInstanceErrors -Instance $Instance -Schema $Schema -RootSchema $Schema)
}
