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

. (Join-Path $PSScriptRoot 'ProjectContract.ps1')

if ([string]::IsNullOrWhiteSpace($ProjectRoot)) {
    $ProjectRoot = (Get-Location).Path
}
$ProjectRoot = Get-SharnouCanonicalProjectRoot -ProjectRoot $ProjectRoot

$ideRepositoryRoot = Split-Path -Parent $PSScriptRoot
$nativeCompilerBridge = Join-Path $ideRepositoryRoot 'toolchain/Invoke-SharnouCompiler.ps1'
$compiler = Join-Path $PSScriptRoot 'Compile-Spp.ps1'
$converter = Join-Path $PSScriptRoot 'Convert-All-IDE-Projects.ps1'
$manifest = Join-Path $ProjectRoot 'Tools/SharnouIDE/honour-war.spp.json'

function Get-SelectedSppSource {
    param([string]$RequestedSource,[string]$Root)

    if (-not [string]::IsNullOrWhiteSpace($RequestedSource)) {
        return $RequestedSource
    }

    foreach ($candidate in @(
        'Tools/SharnouIDE/project/main.spp',
        'project/main.spp'
    )) {
        try {
            [void](Resolve-SharnouProjectRelativePath -ProjectRoot $Root -RelativePath $candidate -RequireExistingFile)
            return $candidate
        } catch {
            continue
        }
    }
    throw 'SPP source was not found. Pass -SppSource with an explicit project-relative path.'
}

if ($Command -eq 'compile-native') {
    if ([string]::IsNullOrWhiteSpace($NativeSource) -or [string]::IsNullOrWhiteSpace($NativeOutput)) {
        throw 'compile-native requires -NativeSource and -NativeOutput.'
    }
    if (-not (Test-Path -LiteralPath $nativeCompilerBridge -PathType Leaf)) {
        throw "Sharnou native compiler bridge is missing: $nativeCompilerBridge"
    }

    $nativeArguments = @(
        '-NoProfile','-NonInteractive','-ExecutionPolicy','Bypass',
        '-File',$nativeCompilerBridge,
        '-Source',$NativeSource,
        '-Output',$NativeOutput
    )
    if (-not [string]::IsNullOrWhiteSpace($CompilerRoot)) {
        $nativeArguments += @('-CompilerRoot',$CompilerRoot)
    }
    & (Join-Path $PSHOME 'powershell.exe') @nativeArguments
    exit $LASTEXITCODE
}

switch -CaseSensitive ($Command) {
    'validate' {
        $result = Test-SharnouProjectV2 -ManifestPath $manifest -ProjectRoot $ProjectRoot -ExpectedProjectId 'honour-war'
        Write-Host ("PASS: read-only Sharnou Project Protocol validation ({0}); manifest SHA-256 {1}." -f $result.Schema, $result.ManifestSha256) -ForegroundColor Green
        Write-Host 'No project files, metadata or build outputs were created or modified.'
        exit 0
    }

    'migrate' {
        $result = Convert-SharnouProjectV1ToV2 -ProjectRoot $ProjectRoot -SourceRelativePath $MigrationSource -OutputRelativePath $MigrationOutput -ReceiptRelativePath $MigrationReceipt
        if (-not $result.SourcePreserved) {
            throw 'Migration source bytes changed during migration; refusing a success disposition.'
        }
        Write-Host 'MIGRATION WRITTEN / NOT QUALIFIED' -ForegroundColor Yellow
        Write-Host ("Source SHA-256: {0}" -f $result.SourceSha256)
        Write-Host ("Output SHA-256: {0}" -f $result.OutputSha256)
        Write-Host ("Output: {0}" -f $result.OutputPath)
        Write-Host ("Receipt: {0}" -f $result.ReceiptPath)
        exit 0
    }

    'convert' {
        if (-not (Test-Path -LiteralPath $converter -PathType Leaf)) {
            throw "Legacy metadata discovery script is missing: $converter"
        }
        & (Join-Path $PSHOME 'powershell.exe') -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $converter -ProjectRoot $ProjectRoot
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        exit 0
    }

    'compile' {
        [void](Test-SharnouProjectV2 -ManifestPath $manifest -ProjectRoot $ProjectRoot -ExpectedProjectId 'honour-war')
        if (-not (Test-Path -LiteralPath $compiler -PathType Leaf)) {
            throw "SPP compiler is missing: $compiler"
        }
        $selectedSource = Get-SelectedSppSource -RequestedSource $SppSource -Root $ProjectRoot
        & $compiler -ProjectRoot $ProjectRoot -Source $selectedSource -Output $SppOutput -Receipt $SppReceipt -ProjectId 'honour-war'
        exit 0
    }

    { $_ -in @('self-test','runtime-test','run') } {
        throw 'The optional IDE runtime bridge is DEFERRED under IDE-RUNTIME-01. It does not launch a path-only or unqualified executable. Launch SharnouEngine.exe directly; the Engine remains the authoritative entry point.'
    }

    default {
        throw ("Unsupported Sharnou IDE command '{0}'." -f $Command)
    }
}
