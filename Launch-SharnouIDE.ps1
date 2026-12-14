[CmdletBinding()]
param(
    [string] $ProjectRoot = '',
    [ValidateSet('validate','migrate','convert','compile','compile-native','self-test','runtime-test','run')]
    [string] $Command = 'validate',
    [int] $RuntimeTestSeconds = 300,
    [string] $SppSource = '',
    [string] $SppOutput = 'Build/Runtime/honour-war.sppc.json',
    [string] $SppReceipt = 'Build/Runtime/honour-war.sppc.receipt.json',
    [string] $MigrationSource = 'protocol/honour-war.spp.json',
    [string] $MigrationOutput = 'Tools/SharnouIDE/honour-war.v2.migrated.json',
    [string] $MigrationReceipt = 'Tools/SharnouIDE/honour-war.v2.migration-receipt.json',
    [string] $NativeSource = '',
    [string] $NativeOutput = '',
    [string] $CompilerRoot = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($ProjectRoot)) {
    $ProjectRoot = (Get-Location).Path
}
$scriptPath = Join-Path $PSScriptRoot 'src/SharnouIDE.ps1'
if (-not (Test-Path -LiteralPath $scriptPath -PathType Leaf)) {
    throw "Sharnou IDE controller is missing: $scriptPath"
}

$arguments = @(
    '-NoProfile','-NonInteractive','-ExecutionPolicy','Bypass',
    '-File',$scriptPath,
    '-ProjectRoot',$ProjectRoot,
    '-Command',$Command,
    '-RuntimeTestSeconds',[string]$RuntimeTestSeconds,
    '-SppOutput',$SppOutput,
    '-SppReceipt',$SppReceipt,
    '-MigrationSource',$MigrationSource,
    '-MigrationOutput',$MigrationOutput,
    '-MigrationReceipt',$MigrationReceipt
)
if (-not [string]::IsNullOrWhiteSpace($SppSource)) {
    $arguments += @('-SppSource',$SppSource)
}
if (-not [string]::IsNullOrWhiteSpace($NativeSource)) {
    $arguments += @('-NativeSource',$NativeSource)
}
if (-not [string]::IsNullOrWhiteSpace($NativeOutput)) {
    $arguments += @('-NativeOutput',$NativeOutput)
}
if (-not [string]::IsNullOrWhiteSpace($CompilerRoot)) {
    $arguments += @('-CompilerRoot',$CompilerRoot)
}

& (Join-Path $PSHOME 'powershell.exe') @arguments
exit $LASTEXITCODE
