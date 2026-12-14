param(
    [string]$ProjectRoot = "",
    [ValidateSet("validate","migrate-project","convert","compile","compile-native","self-test","runtime-test","run")][string]$Command = "validate",
    [int]$RuntimeTestSeconds = 300,
    [string]$NativeSource = "",
    [string]$NativeOutput = "",
    [string]$CompilerRoot = "",
    [string]$ManifestPath = "",
    [string]$IntegrationPath = ""
)

$ErrorActionPreference = "Stop"
if ([string]::IsNullOrWhiteSpace($ProjectRoot)) { $ProjectRoot = (Get-Location).Path }
$ProjectRoot = [IO.Path]::GetFullPath($ProjectRoot)
$ideRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$ideRepositoryRoot = Split-Path -Parent $ideRoot
$nativeCompilerBridge = Join-Path $ideRepositoryRoot "toolchain\Invoke-SharnouCompiler.ps1"
$compiler = Join-Path $ideRoot "Compile-Spp.ps1"
$converter = Join-Path $ideRoot "Convert-All-IDE-Projects.ps1"
$migrator = Join-Path $ideRoot "Migrate-SharnouProject.ps1"
$bridge = Join-Path $ideRoot "EngineBridge.ps1"

if ([string]::IsNullOrWhiteSpace($ManifestPath)) {
    $ManifestPath = Join-Path $ProjectRoot "Tools\SharnouIDE\honour-war.spp.json"
}
if ([string]::IsNullOrWhiteSpace($IntegrationPath)) {
    $IntegrationPath = Join-Path $ProjectRoot "Tools\SharnouIDE\sharnou-ide-engine.integration.json"
}
$source = Join-Path $ProjectRoot "Tools\SharnouIDE\project\main.spp"
$outputRelative = "Build/Runtime/honour-war.sppc.json"

. (Join-Path $ideRoot "StrictJson.ps1")
. (Join-Path $ideRoot "ProjectContracts.ps1")

function Validate-Contract {
    if (-not (Test-Path -LiteralPath $ManifestPath -PathType Leaf)) {
        throw "Sharnou Project Protocol manifest is missing: $ManifestPath"
    }
    if (-not (Test-Path -LiteralPath $IntegrationPath -PathType Leaf)) {
        throw "Sharnou IDE/Engine integration contract is missing: $IntegrationPath"
    }

    $result = Test-SharnouProjectContract -ManifestPath $ManifestPath -IntegrationPath $IntegrationPath -ProjectRoot $ProjectRoot
    foreach ($diagnostic in $result.diagnostics) {
        Write-Warning $diagnostic
    }
    foreach ($errorMessage in $result.errors) {
        Write-Error -Message $errorMessage -ErrorAction Continue
    }
    if ($result.status -ne "ACCEPT") {
        throw ("Project contract disposition is {0}; validation is read-only and did not modify the project." -f $result.status)
    }

    Write-Host "PASS: strict sharnou-project/2 and IDE/Engine integration contract validation."
    Write-Host ("Manifest profile: " + $result.manifest_profile)
    Write-Host ("Integration profile: " + $result.integration_profile)
}

function Convert-LegacyIdeMetadata {
    if (-not (Test-Path -LiteralPath $converter -PathType Leaf)) {
        throw "IDE conversion controller missing: $converter"
    }
    $arguments = @("-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", $converter, "-ProjectRoot", $ProjectRoot)
    & powershell.exe @arguments
    if ($LASTEXITCODE -ne 0) { throw "Legacy IDE metadata conversion failed with exit code $LASTEXITCODE." }
}

function Migrate-LegacyProject {
    if (-not (Test-Path -LiteralPath $migrator -PathType Leaf)) {
        throw "Project schema migration controller missing: $migrator"
    }
    $arguments = @("-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", $migrator, "-ProjectRoot", $ProjectRoot)
    & powershell.exe @arguments
    if ($LASTEXITCODE -ne 0) { throw "Project schema migration failed with exit code $LASTEXITCODE." }
}

function Compile-Project {
    if (-not (Test-Path -LiteralPath $compiler -PathType Leaf)) {
        throw "SPP compiler missing: $compiler"
    }
    if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
        throw "Honour War SPP source missing: $source"
    }
    $arguments = @(
        "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
        "-File", $compiler, "-Source", $source,
        "-Output", $outputRelative, "-ProjectRoot", $ProjectRoot
    )
    & powershell.exe @arguments
    if ($LASTEXITCODE -ne 0) { throw "SPP compilation failed with exit code $LASTEXITCODE." }
}

# Native Sharnou source compilation is intentionally separate from SPP validation.
if ($Command -eq "compile-native") {
    if ([string]::IsNullOrWhiteSpace($NativeSource)) {
        throw "compile-native requires -NativeSource <file.sharnou>."
    }
    if ([string]::IsNullOrWhiteSpace($NativeOutput)) {
        throw "compile-native requires -NativeOutput <file.exe>."
    }
    if (-not (Test-Path -LiteralPath $nativeCompilerBridge -PathType Leaf)) {
        throw "Sharnou native compiler bridge missing: $nativeCompilerBridge"
    }

    $nativeArguments = @(
        "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
        "-File", $nativeCompilerBridge,
        "-Source", $NativeSource,
        "-Output", $NativeOutput
    )
    if (-not [string]::IsNullOrWhiteSpace($CompilerRoot)) {
        $nativeArguments += @("-CompilerRoot", $CompilerRoot)
    }

    & powershell.exe @nativeArguments
    exit $LASTEXITCODE
}

if ($Command -eq "migrate-project") {
    Migrate-LegacyProject
    exit 0
}

if ($Command -eq "convert") {
    Convert-LegacyIdeMetadata
    exit 0
}

# Validation is deliberately read-only. It neither migrates metadata nor emits bytecode.
Validate-Contract
if ($Command -eq "validate") { exit 0 }

Compile-Project
if ($Command -eq "compile") { exit 0 }

if (-not (Test-Path -LiteralPath $bridge -PathType Leaf)) {
    throw "Sharnou Engine bridge missing: $bridge"
}
$bridgeArguments = @(
    "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
    "-File", $bridge,
    "-ProjectRoot", $ProjectRoot,
    "-Command", $Command,
    "-RuntimeTestSeconds", $RuntimeTestSeconds
)
& powershell.exe @bridgeArguments
exit $LASTEXITCODE
