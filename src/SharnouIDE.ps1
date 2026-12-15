[CmdletBinding()]
param(
    [string]$ProjectRoot = '',
    [ValidateSet('validate','convert','compile','compile-native','self-test','runtime-test','run')][string]$Command = 'validate',
    [int]$RuntimeTestSeconds = 300,
    [string]$NativeSource = '',
    [string]$NativeOutput = '',
    [string]$CompilerRoot = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if ([string]::IsNullOrWhiteSpace($ProjectRoot)) { $ProjectRoot = (Get-Location).Path }
$ProjectRoot = [IO.Path]::GetFullPath($ProjectRoot)
$ideRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$ideRepositoryRoot = Split-Path -Parent $ideRoot
. (Join-Path $ideRoot 'ProjectProtocol.ps1')

$manifest = Join-Path $ProjectRoot 'Tools\SharnouIDE\honour-war.spp.json'
$integration = Join-Path $ProjectRoot 'Tools\SharnouIDE\sharnou-ide-engine.integration.json'
$source = Join-Path $ProjectRoot 'Tools\SharnouIDE\project\main.spp'
$output = Join-Path $ProjectRoot 'Build\Runtime\honour-war.sppc.json'
$converter = Join-Path $ideRoot 'Convert-All-IDE-Projects.ps1'
$bridge = Join-Path $ideRoot 'EngineBridge.ps1'
$nativeCompilerBridge = Join-Path $ideRepositoryRoot 'toolchain\Invoke-SharnouCompiler.ps1'

function Get-ValidatedProject {
    if (-not (Test-Path -LiteralPath $manifest -PathType Leaf)) { throw 'Sharnou Project Protocol manifest is missing.' }
    $document = Read-SharnouJsonFile -Path $manifest
    [void](Test-SharnouProjectDocument -Document $document)
    if (-not (Test-Path -LiteralPath $integration -PathType Leaf)) { throw 'Sharnou IDE/Engine integration contract is missing.' }
    $integrationDocument = Read-SharnouJsonFile -Path $integration
    if ($integrationDocument.schema -notin @('sharnou-ide-engine-integration/3','sharnou-ide-engine-integration/4')) {
        throw 'Unsupported IDE/Engine integration contract schema.'
    }
    if ($integrationDocument.project_id -cne $document.canonical_identity.project_id) { throw 'Integration contract project identity mismatch.' }
    if ($integrationDocument.ide.id -cne 'Sharnou-IDE' -or $integrationDocument.engine.id -cne 'SharnouEngine') {
        throw 'Integration contract IDE/Engine identities mismatch.'
    }
    return $document
}

function Invoke-ExplicitLegacyMetadataConversion {
    if (-not (Test-Path -LiteralPath $converter -PathType Leaf)) { throw 'IDE conversion controller missing.' }
    # Repository-side conversion harness only; it is not part of the Engine product runtime.
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $converter -ProjectRoot $ProjectRoot
    if ($LASTEXITCODE -ne 0) { throw ("Legacy metadata conversion failed with exit code {0}." -f $LASTEXITCODE) }
}

function Invoke-SppCompile {
    $document = Get-ValidatedProject
    if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { throw 'Honour War SPP source missing.' }
    $compiler = Join-Path $ideRoot 'Compile-Spp.ps1'
    if (-not (Test-Path -LiteralPath $compiler -PathType Leaf)) { throw 'SPP compiler harness missing.' }
    & $compiler -Source $source -Output $output -ProjectRoot $ProjectRoot -ProjectId $document.canonical_identity.project_id
}

if ($Command -eq 'validate') {
    # Validation is intentionally read-only: no migration, compilation, build,
    # directory creation, output publication, or runtime process is started.
    $validated = Get-ValidatedProject
    Write-Host ("PASS: validated project {0}; validation performed no writes." -f $validated.canonical_identity.project_id)
    exit 0
}

if ($Command -eq 'convert') {
    $null = Get-ValidatedProject
    Invoke-ExplicitLegacyMetadataConversion
    exit 0
}

if ($Command -eq 'compile') {
    Invoke-SppCompile
    exit 0
}

# The following commands are repository-side development harness operations.
# They are not evidence of an Engine-hosted native IDE or embedded Compiler.
if ($Command -eq 'compile-native') {
    if ([string]::IsNullOrWhiteSpace($NativeSource)) { throw 'compile-native requires -NativeSource <file.sharnou>.' }
    if ([string]::IsNullOrWhiteSpace($NativeOutput)) { throw 'compile-native requires -NativeOutput <file.exe>.' }
    if (-not (Test-Path -LiteralPath $nativeCompilerBridge -PathType Leaf)) { throw "Sharnou native compiler bridge missing: $nativeCompilerBridge" }
    $nativeArguments = @('-NoProfile','-NonInteractive','-ExecutionPolicy','Bypass','-File',$nativeCompilerBridge,'-Source',$NativeSource,'-Output',$NativeOutput)
    if (-not [string]::IsNullOrWhiteSpace($CompilerRoot)) { $nativeArguments += @('-CompilerRoot',$CompilerRoot) }
    & powershell.exe @nativeArguments
    if ($LASTEXITCODE -ne 0) { throw ("Native compiler harness failed with exit code {0}." -f $LASTEXITCODE) }
    exit 0
}

Invoke-SppCompile
if (-not (Test-Path -LiteralPath $bridge -PathType Leaf)) { throw 'Sharnou Engine bridge missing.' }
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $bridge -ProjectRoot $ProjectRoot -Command $Command -RuntimeTestSeconds $RuntimeTestSeconds
if ($LASTEXITCODE -ne 0) { throw ("Engine bridge command failed with exit code {0}." -f $LASTEXITCODE) }
exit 0
