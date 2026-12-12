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

## Registered source adapters and Engine-owned cooking

The IDE is an optional authoring/migration/review client. It does not grant source-format support merely because a file can be selected. Intake is limited to explicitly registered adapters whose input bounds, provenance and failure behavior have been qualified.

Honour War's current asset contract is:

- **glTF/GLB:** authored/interchange/bootstrap 3D scene and geometry inputs. Validate source containers and cook accepted content into a versioned Sharnou-native geometry/scene package. They are not final production runtime containers.
- **KTX2:** canonical 3D texture intake/cook container. Engine-owned container validation, format selection/transcoding, mip/color-space checks, resource creation and GPU upload are separate stages. Direct KTX2 sampling is not assumed.
- **AVIF:** shipped raster/2D/UI imagery only; not a replacement for 3D material textures.
- **FBX/OBJ:** conditional source/interchange formats only after a Sharnou-owned importer is registered and independently qualified. No qualified importer is currently established, so preserve these files as archive/reference inputs only.
- **Unknown formats:** preserve for inspection, but do not convert, generate from or publish to runtime without a registered and qualified adapter.

Every cook job must be explicit and non-destructive. It preserves original source bytes and records source/output SHA-256, adapter identity/version, configuration, schema and diagnostics. Unknown required content fails closed. Format recognition or a static validator does not prove an importer, cooker, transcoder, GPU upload or runtime loader exists.


## Rejected development dependencies

Honour War does not use, invoke, install, bootstrap or download Visual Studio, MSBuild, Windows SDK development installations, CMake, vcpkg, Unity, Unreal Engine or other external programming tools.

Legacy IDE/project metadata is migration input only. Legacy IDEs are not runtime controllers.

The IDE must not silently download or install a compiler, SDK, IDE, build system or runtime dependency.

## Optional runtime bridge and direct-launch boundary

The IDE bridge may launch only an already-existing approved SharnouEngine runtime. This bridge is optional; SharnouEngine.exe must ultimately provide its own startup, local-project and workbench path. Those direct-Engine workspace/editor capabilities are not yet qualified (#101/#118).

A completed game must be delivered as a standalone project-named executable/package and must not require SharnouEngine.exe or Sharnou-IDE (#115). A gameplay PASS requires actual executable runtime evidence; static policy validation is not gameplay evidence.


## Honour War SPP project-version policy

`sharnou-project/2` is canonical for new projects and newly saved canonical projects. `sharnou-project/1` is a legacy import format only, accepted through an explicit deterministic non-destructive v1-to-v2 migration. The original v1 bytes are preserved; migration emits a v2 document and a receipt containing source/output hashes, migration version, mapped/defaulted fields and diagnostics. Unknown major schema versions fail closed. No silent coercion is permitted. `sharnou-bytecode/1` remains a separate compiled-bytecode contract.

The checked-in `protocol/honour-war.spp.json` is retained as a legacy v1 import fixture; its presence does not make v1 canonical for new projects and does not prove a migration implementation is qualified.
