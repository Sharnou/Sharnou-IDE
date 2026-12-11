# Sharnou IDE

Sharnou IDE is an optional Sharnou-owned authoring, migration, conversion and review client for SharnouEngine projects, including Honour War (honour-war). It is not required to launch SharnouEngine.exe directly or to play a completed standalone game.

## Optional Honour War authoring handoff

When the user chooses the IDE workflow:

`Sharnou IDE (optional) -> SPP -> SharnouEngine`

Direct developer launch is owned by SharnouEngine.exe. The player delivery target is a project-named executable such as HonourWar.exe, independent of the Engine and IDE.

Canonical repositories:

- Honour War: https://github.com/Sharnou/Honour-War
- Sharnou IDE: https://github.com/Sharnou/Sharnou-IDE
- Sharnou Engine: https://github.com/Sharnou/Sharnou-Engine
- Sharnou Compiler: https://github.com/Sharnou/Sharnou-Compiler

Within an IDE-originated authoring session, Sharnou IDE performs project identity checks, SPP authoring and SPP compilation to engine-consumable JSON bytecode. Its bridge may locate an existing Engine build and invoke self-test, runtime-test or launch for convenience. It does not own or gate direct Engine launch, and its validation results do not replace the Engine's own validation.

## Native Sharnou source compiler integration

The IDE now has an explicit, opt-in bridge for `.sharnou` source files:

`toolchain/Invoke-SharnouCompiler.ps1`

The IDE exposes this bridge through `src/SharnouIDE.ps1 -Command compile-native`. It invokes the locally checked-out Sharnou Compiler Stage 0 bootstrap and then runs the compiler repository's independent PE verifier before publishing an AMD64 PE32+ executable. The compiler source and verifier are pinned by Git blob identity in `toolchain/sharnou-compiler.contract.json`; a changed or mismatched compiler checkout is rejected.

Example (64-bit Windows PowerShell 5.1):

```powershell
.\src\SharnouIDE.ps1 -Command compile-native -NativeSource ..\Sharnou-Compiler\Examples\ControlFlow\IfElse.sharnou -NativeOutput .\Build\IfElse.exe -CompilerRoot ..\Sharnou-Compiler
```

The current compiler is a PowerShell/.NET bootstrap that emits native x64 machine code. Its repository-verified language milestone is 7A: `if`, `else`, `while`, and signed integer comparisons. This is not yet a native self-hosted `SharnouCompiler.exe`; structs, pointers, arrays, function pointers, and a self-hosted compiler remain future work.

This bridge is deliberately separate from SPP. SPP still produces `sharnou-bytecode/1` JSON for SharnouEngine. The bridge compiles `.sharnou` programs to Windows AMD64 PE32+ executables; it does not compile SPP, C++ engine sources, or produce a native `SharnouIDE.exe`.

The compiler checkout must already exist locally. Set `SHARNOU_COMPILER_ROOT` or pass `-CompilerRoot`; the IDE does not download or install a compiler or toolchain.

## Universal format intake

Sharnou IDE is format-agnostic at the input boundary. Honour War and SharnouEngine may send files in any format. The IDE detects, validates, classifies, preserves, converts/imports, and routes each input through the appropriate registered adapter.

Input acceptance is not the same as native runtime support. If SharnouEngine requires another representation, Sharnou IDE performs the required transformation before handing the result to the engine.

See architecture/UNIVERSAL_ASSET_AUTOMATION.md for the automation contract.

## Automatic Honour War / SharnouEngine jobs

The IDE automatically handles requested work originating from either Honour War or SharnouEngine:

- import and format inspection
- conversion and canonicalization
- model/material validation
- texture processing
- dependency resolution
- SPP generation/compilation
- project graph synchronization
- SharnouEngine compatibility checks
- incremental rebuilds
- stale-output detection
- runtime smoke tests
- real-runtime evidence capture
- diagnostics and repair suggestions
- provenance and source/output hashing

Original source assets are preserved.

## Honour War runtime asset policy

The IDE input boundary may accept registered source formats, while the canonical Sharnou runtime roles remain:
- glTF 2.x / GLB: runtime 3D scenes and models.
- KTX2 with KHR_texture_basisu: runtime 3D textures, subject to the Engine's qualified profile and adapter support.
- AVIF: shipped 2D/raster visuals such as UI, HUD, icons, portraits and backgrounds.
- FBX/OBJ: source/interchange model inputs; convert to an admitted glTF/GLB runtime asset before packaging.

AVIF-only applies to shipped 2D/raster imagery. It does not reject glTF/GLB or KTX2. The existence of an accepted format contract is not proof that every parser, decoder, transcoder or GPU path is implemented; Engine-side glTF/GLB work remains under #129, while KTX2/Basis and GPU streaming qualification remains under #72.

## Rejected development dependencies

Honour War does not use, invoke, install, bootstrap or download Visual Studio, MSBuild, Windows SDK development installations, CMake, vcpkg, Unity, Unreal Engine or other external programming tools.

Legacy IDE/project metadata is migration input only. Legacy IDEs are not runtime controllers.

The IDE must not silently download or install a compiler, SDK, IDE, build system or runtime dependency.

## Optional runtime bridge and direct-launch boundary

The IDE bridge may launch only an already-existing approved SharnouEngine runtime. This bridge is optional; SharnouEngine.exe must ultimately provide its own startup, local-project and workbench path. Those direct-Engine workspace/editor capabilities are not yet qualified (#101/#118).

A completed game must be delivered as a standalone project-named executable/package and must not require SharnouEngine.exe or Sharnou-IDE (#115). A gameplay PASS requires actual executable runtime evidence; static policy validation is not gameplay evidence.
