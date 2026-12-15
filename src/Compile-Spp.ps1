[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$Source,
    [Parameter(Mandatory=$true)][string]$Output,
    [Parameter(Mandatory=$true)][string]$ProjectRoot,
    [string]$ProjectId = '',
    [switch]$VerifyAssets
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'ProjectProtocol.ps1')

$projectRootFull = [IO.Path]::GetFullPath($ProjectRoot)
$manifestPath = Join-Path $projectRootFull 'Tools\SharnouIDE\honour-war.spp.json'
$manifest = Read-SharnouJsonFile -Path $manifestPath
[void](Test-SharnouProjectDocument -Document $manifest)
if ([string]::IsNullOrWhiteSpace($ProjectId)) { $ProjectId = [string]$manifest.canonical_identity.project_id }
if ($ProjectId -cne [string]$manifest.canonical_identity.project_id) {
    throw 'Requested SPP project id does not match the validated project manifest.'
}

$sourceFull = [IO.Path]::GetFullPath($Source)
$outputFull = [IO.Path]::GetFullPath($Output)
$result = ConvertTo-SharnouBytecodeFile -Source $sourceFull -ProjectRoot $projectRootFull -ProjectId $ProjectId -Output $outputFull -VerifyAssets:$VerifyAssets
Write-Host ("PASS: compiled {0} SPP commands -> {1}" -f $result.command_count,$outputFull)
Write-Host ("Source SHA-256: {0}" -f $result.source_sha256)
Write-Host ("Bytecode SHA-256: {0}" -f $result.output_sha256)
