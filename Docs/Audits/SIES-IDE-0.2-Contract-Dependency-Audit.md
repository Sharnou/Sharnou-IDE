# SIES-IDE-0.2 — Contract and Dependency Graph Audit

**Audit date:** 2026-12-15  
**Repository:** Sharnou/Sharnou-IDE  
**Mode:** READ-ONLY CONTRACT / DEPENDENCY AUDIT  
**Disposition of this report:** COMPLETE — independent qualification review pending  
**Predecessor:** SIES-IDE-0.1, accepted through issue #5 on 2026-12-15  
**Audited IDE main HEAD:** ae596680806e7534feddd0889150874fb32fee49  
**Audit branch:** audit/sies-ide-0-2-20261215  
**Scope:** exact source and contract inspection only. No scripts, workflows, compiler, verifier, runtime, adapter, or generated executable were executed.

## 1. Executive result

The IDE is currently a PowerShell controller and a set of project-side integration scripts. Its SPP compiler, optional native Sharnou Compiler bridge, and Engine process bridge are real bounded source implementations. The repository does not establish a native desktop IDE, strict SPP v2 implementation, project dependency graph, IDE-owned job scheduler, executable asset-adapter registry, asset cooker, debugger, profiler, native package, or release artifact.

The dependency audit establishes the following:

1. **Compiler edge:** the native Sharnou source compiler is an optional IDE command, not the SPP compiler and not a qualified C++ Engine compiler. The workflow checks out an exact Compiler commit, but the local bridge enforces two Git blob identities rather than the commit identity recorded in its contract. No child-process timeout or structured build-evidence manifest is present.
2. **Engine edge:** the IDE consumes a local Engine contract and a project manifest. EngineBridge selects the first existing runtime path; it does not verify the executable hash, version, import table, or approved release identity. It does not emit an evidence package or capture a complete structured process record.
3. **Honour War edge:** the checked-in schemas and the controller's field accesses do not agree. The IDE sample integration schema is older than the current Honour War integration schema. The v2 project manifest stores the forbidden dependency list under build_policy.forbidden, while the IDE controller reads a top-level forbidden_project_dependencies field.
4. **Asset edge:** no executable asset adapter registry, conversion worker, cooker, or job scheduler exists in the IDE source tree. Honour War has a separate Python asset scanner, but it is not an IDE adapter or a conversion pipeline. Engine source has limited glTF bootstrap and KTX2 header-validation code, not a qualified full importer/transcoder/GPU-upload route.
5. **Product authority:** owner decisions DEC-001 through DEC-005 and DEC-007 are explicitly recorded in the Compiler ecosystem decision-register candidate. They establish Engine-owned cooking, source-to-cooked asset boundaries, project schema v2, and SharnouEngine.exe as the required direct product entry point with Sharnou-IDE optional. The current default branches still contain the older exclusive-IDE wording. Coordinated corrections exist as open, unmerged PR candidates.
6. **Build compatibility:** the IDE's pinned Stage0 compiler is a Sharnou-language bootstrap. The Engine source is C++23 and its build script expects a C++-style compiler CLI. The Engine-side implementation-truth record confirms that these are not currently compatible. DEC-006 remains a technical proof gate; the IDE's compile-native command does not solve the Engine build route.

**Audit outcome:** the policy decisions and compatibility target are identifiable, and every inspected edge can be classified. Mainline adoption and implementation remain deferred where the source or candidate PRs do not yet demonstrate the required behavior. This report accepts no runtime, asset, compiler, GUI, or product capability.

## 2. Exact repository and candidate identity register

### 2.1 Default-branch baselines inspected

| Repository | Default ref | Exact commit | Relevant files / blobs |
|---|---|---|---|
| Sharnou-IDE | main | ae596680806e7534feddd0889150874fb32fee49 | src/SharnouIDE.ps1 a56104e0b8812b94babdcd9a0d6193a443c3cb9b; src/Compile-Spp.ps1 7ed97ebdb58abde78571e470e5a7ac6d5e8344fd; src/EngineBridge.ps1 f9c3df4e4b45bbf29e209f1941d9764d2e22f2cf; toolchain/Invoke-SharnouCompiler.ps1 785e35240e8338433622678332dc2f958b3172a3; toolchain/sharnou-compiler.contract.json 6994061d5966c65a9257aac8b1796a3af4d1ec18; engine/sharnou-engine.contract.json a6fae83ba8652c2607f9ab67c0203b66bb9c4c2d |
| Sharnou-Engine | main | 4102ae293b1e9fa2c44e271c3f3b4f425603e924 | SHARNOU_IDE_INTEGRATION.json ccf881f1e76621372a9bb6d2e904308fc2b68f6e; toolchain/sharnou-toolchain.contract.json 2fff6bb8420991a87e7a0797580d362df9b3c2d7; src/asset/AssetFormatPolicy.hpp a1658e7614c843c747d2848bf8cccca0b5f6fa3a; src/asset/Ktx2Container.hpp 1f30613e3252d4a0c162014f4cbfb171139d809f; src/asset/RuntimeAssetIntake.hpp 3c013744c5f43dc1fa59dc939826d00fe154119e; src/SharnouEngine.cpp 41eed35c2f676d9e65d2b7184718728264ea1243; src/RuntimeSelfTest.cpp 72e1618ebcfde50a2e5f0559c0ddc6c953565cca |
| Honour-War | main | 6608c5607e187f05b39b198eeb595c2e89af595b | Tools/SharnouIDE/honour-war.spp.json e6f34b36c552c08108f36343a177c6004f970e47; Tools/SharnouIDE/sharnou-ide-engine.integration.json ad8d5fb288676eb3d4bf352c69f08ab39bd42406; Tools/SharnouIDE/Compile-Spp.ps1 5f3e06c1726af56578ace73d7406b72c0299e470; Tools/SharnouIDE/project/main.spp 112b256a48bc1b6578511c9cb806cca0fdafcb7c; Tools/sharnou_asset_registry.py 7084864a24ea0b17946b196f856671a17f8a31a3; Engine/SharnouEngine/SHARNOU_ASSET_FORMATS.md 2ee5ac0972edc56a20dae93d32b3017f126ad232; Engine/SharnouEngine/SHARNOU_FORMAT_SYNC.json 1aaeb2a85ea992dcf91307e316b56cb8dedfed99 |
| Sharnou-Compiler | Sharnou-Compiler | a460d4b5131bd8a7d1cfcb3ff34ae6cd18224fb3 | Shared Docs/FileFormats.md 8947f4f3b0231a9662cc45dcfd4263f3a700a98f; pinned Stage0/SharnouCompiler.ps1 ee01ef77b068df5d149934fbf463c43b34c54bf3; pinned Tools/SharnouPEVerify.ps1 3606b57920043882a2277ad41fd0e0578156944a |

The IDE frozen HEAD is also the source baseline accepted in SIES-IDE-0.1. The Engine and Honour War commits above are the exact refs used for this audit, not inferred from branch names alone.

### 2.2 Exact pins and coordinated but unmerged candidates

| Repository | Candidate ref / PR | Exact head | State at audit |
|---|---|---|---|
| Sharnou-IDE | PR #7, docs/optional-authoring-client-contract | a7fab23cd8a2148a35e375293abb24ab77b0dc52 | OPEN / DRAFT / UNMERGED |
| Sharnou-Engine | PR #139, fix/runtime-architecture-truth-20261212 | 3c61e778a9cad8de80ab65aa746425fcd4bc3f8e | OPEN / NOT DRAFT / UNMERGED |
| Sharnou-Engine | PR #136, docs/direct-engine-optional-ide-contract | de98143537f9a54a4345f1cd428a8d1b089b32b9 | OPEN / DRAFT / UNMERGED |
| Honour-War | PR #17, docs/optional-ide-standalone-game-contract | 964e3844d08f7c09d3bb908171ced680860002a8 | OPEN / DRAFT / UNMERGED |
| Sharnou-Compiler | PR #228, DGA portfolio decision and audit candidate | 4c9374764e9d410d9f0996061cc3d54eb75862a4 | OPEN / DRAFT / UNMERGED |

The native IDE Compiler bridge uses pinned Compiler commit 352c65e05524d494970b2d8b52b7089d12d19435. The current Compiler default branch is 87 commits ahead and zero commits behind that pin. The exact Stage0 and PE-verifier Git blob identities remain ee01ef77b068df5d149934fbf463c43b34c54bf3 and 3606b57920043882a2277ad41fd0e0578156944a respectively.

The coordinated candidate copies of Docs/FileFormats.md in Compiler PR #228, IDE PR #7, Engine PR #139 and Honour War PR #17 all have the same Git blob SHA: 3309d7b41b1b540eef384592673509b9a8a88242. The current default-branch copies inspected still have the earlier shared blob SHA 8947f4f3b0231a9662cc45dcfd4263f3a700a98f. Candidate equality is a reproducible document-sync result; it is not proof that the candidates were merged or that their implementations work.

Compiler PR #228 carries Docs/ECOSYSTEM-DECISIONS.md at blob 36cf6d5a5cfaf18793ba22ba1d6bc94d634f47cd. It records DEC-001 through DEC-005 and DEC-007 as owner dispositions and DEC-006 as a technical proof gate. The candidate is not merged into the Compiler default branch, so the report cites it as the recorded policy artifact and separately records its unmerged status.

## 3. Directed dependency graph

### 3.1 IDE → Compiler

**Direction and boundary**

SharnouIDE.ps1 invokes the native compiler bridge only for the explicit compile-native command. The standard SPP compile command calls the IDE's own PowerShell Compile-Spp.ps1 and does not use Sharnou Compiler.

**Contract and process**

- Compiler contract schema: sharnou-ide-compiler-contract/1.
- Declared Compiler commit: 352c65e05524d494970b2d8b52b7089d12d19435.
- Declared bootstrap: Stage0/SharnouCompiler.ps1, Git blob ee01ef77b068df5d149934fbf463c43b34c54bf3.
- Declared verifier: Tools/SharnouPEVerify.ps1, Git blob 3606b57920043882a2277ad41fd0e0578156944a.
- Host: Windows, Windows PowerShell 5.1, 64-bit process.
- The IDE launches powershell.exe with -NoProfile, -NonInteractive, -ExecutionPolicy Bypass, -File, -Source and -Output arguments. It then invokes the verifier with -Path against the staged output.
- Source and output arguments are resolved to full paths. The child inherits the caller's environment and current working directory; the bridge does not explicitly set a child working directory or sanitize the inherited environment.
- Compiler and verifier stdout/stderr are redirected to separate log files. Exit codes are checked. A staged file is required. The prior output is replaced only after the PE verifier passes; the promoted output length and SHA-256 are printed.
- No process timeout, cancellation contract, process-tree termination contract, sandbox, or machine-readable evidence manifest is implemented in this bridge.
- The compiler checkout is local and must already exist. The IDE does not download or install it.
- This dependency is OPTIONAL to the IDE because it is only required for compile-native. It is not the SPP compiler and it does not produce SharnouIDE.exe.

**Identity distinction**

The GitHub Actions workflow checks out Compiler commit 352c65e05524d494970b2d8b52b7089d12d19435. The local bridge, however, validates the two configured file blob identities; it does not inspect the local checkout HEAD or prove that the working tree is at the commit stored in compiler_source_commit. A different checkout containing the same two blobs can pass those file checks. The commit field is therefore a workflow checkout pin, not a local bridge-enforced repository identity.

**Compatibility limit**

The pinned Stage0 contract describes a PowerShell/.NET bootstrap that emits AMD64 PE32+ from .sharnou source and identifies language milestone 7A. It does not establish a self-hosted SharnouCompiler.exe and does not implement the C++ frontend/CLI required by the current Engine build script. The IDE native compiler bridge must not be represented as the Engine compiler/build route.

### 3.2 IDE → Engine

**Direction and boundary**

EngineBridge reads the IDE-owned engine/sharnou-engine.contract.json, reads the target project's Tools/SharnouIDE/honour-war.spp.json, locates an already-existing candidate executable and launches it. The boundary is filesystem plus a child process; the IDE does not own the Engine runtime implementation.

**Current contracts**

- IDE-side contract schema: sharnou-engine-contract/4, blob a6fae83ba8652c2607f9ab67c0203b66bb9c4c2d.
- Engine integration file schema: sharnou-engine-project/2, blob ccf881f1e76621372a9bb6d2e904308fc2b68f6e.
- Engine toolchain contract schema: sharnou-toolchain-contract/2, blob 2fff6bb8420991a87e7a0797580d362df9b3c2d7.
- Current Engine integration declares the IDE as exclusive authority and sets runtime control to Sharnou-IDE. DEC-005 says the intended product model is Engine-owned direct launch and optional IDE. The Engine PR #139 candidate updates the integration authority to optional-authoring-migration-review-client and makes SharnouEngine.exe the product entry point, but it is unmerged.

**Runtime selection and commands**

- IDE EngineBridge selects the first existing file among the project manifest runtime_candidates.
- The static validate path checks that the list is non-empty, then returns; it does not require a candidate file to exist.
- Runtime selection is path-based. The controller does not compare the selected executable SHA-256 to an approved identity record, validate release/build identity, inspect the import table, or bind runtime output to the exact executable bytes.
- The bridge sets SHARNOU_IDE_SESSION, SHARNOU_IDE_REPOSITORY, SHARNOU_ENGINE_ID and SHARNOU_PROJECT_ID, sets the project root as the working directory, then forwards --self-test, --runtime-test=<seconds>, or no argument for run.
- The IDE does not capture stdout/stderr into a structured log, apply a process timeout, retain a complete process record, or emit an independently inspectable runtime evidence bundle. The run path is intentionally long-lived.
- IDE command surface does not expose the Engine contract's --generate command. The Honour War copy of its coordinator has additional generate/full-generate/auto commands, so the two controller surfaces are not identical.
- The Engine product source recognizes --self-test, --runtime-test=<seconds> and --generate. The inspected --self-test path prints fixed PASS messages and returns; it does not invoke the separate RuntimeSelfTest.cpp test program. --runtime-test launches the D3D11 window and runs for the requested duration. --generate checks for a pre-existing generated runtime plan file. None of those command paths, as inspected, produces the IDE's required hash-bound runtime evidence package.
- The workflow and scripts are not proof that an approved SharnouEngine.exe exists. The Engine implementation-truth candidate describes the product build as blocked by the current C++/Stage0 compiler incompatibility.

### 3.3 IDE → Honour War

**Canonical identity and paths**

The current Honour War project ID is honour-war. The project manifest is sharnou-project/2 at blob e6f34b36c552c08108f36343a177c6004f970e47. The integration contract is sharnou-ide-engine.integration/3 at blob ad8d5fb288676eb3d4bf352c69f08ab39bd42406.

The IDE controller expects the target project to contain:
- Tools/SharnouIDE/honour-war.spp.json
- Tools/SharnouIDE/sharnou-ide-engine.integration.json
- Tools/SharnouIDE/project/main.spp
- Build/Runtime/honour-war.sppc.json as the generated bytecode path

Those paths exist in the Honour War main tree. The IDE repository's own project sample is instead stored under project/main.spp and its protocol sample is under protocol/honour-war.spp.json; the two repositories do not provide a single interchangeable project tree layout.

**Field-by-field mapping defects**

The current SharnouIDE.ps1 dereferences the following manifest field paths:
- canonical_identity.project_id and canonical_identity.canonical
- project.id
- ide.id and ide.repository
- engine.id and engine.repository
- asset_format_policy.accepted_input_formats, automatic_conversion, runtime_3d_scene_formats, runtime_3d_texture_formats and runtime_2d_formats
- build_policy.network_downloads, external_tool_bootstrap and external_ide_authoring
- top-level forbidden_project_dependencies

The Honour War main manifest has the identity, project, ide, engine, asset_format_policy and build_policy objects. However, the forbidden list is nested at build_policy.forbidden; the top-level forbidden_project_dependencies property consumed by the IDE is absent. The controller and its tests do not negotiate a schema version before dereferencing fields.

The current SharnouIDE.ps1 also dereferences the integration paths ide.id, engine.id, asset_policy.accepted_input_formats, asset_policy.conversion, formats.3d_scene, formats.3d_textures, formats.ui_2d, external_tool_policy.downloads, external_tool_policy.bootstrap and external_tool_policy.forbidden.

The Honour War main integration schema 3 contains those general groups, while the IDE repository's checked-in integration sample schema sharnou-ide-engine-integration/1 uses visual_policy and external_tool_policy but does not contain the asset_policy and formats objects consumed by the controller. The IDE controller does not explicitly reject or migrate that older schema.

The current IDE protocol sample is sharnou-project/1 and does not contain the complete current project manifest fields. The current Honour War manifest is sharnou-project/2. DEC-004 records the compatibility decision but does not itself supply a parser or migration implementation.

**SPP source and bytecode**

- Honour War main has a 22-command SPP handoff source at Tools/SharnouIDE/project/main.spp, blob 112b256a48bc1b6578511c9cb806cca0fdafcb7c.
- The Honour War-local Compile-Spp.ps1 has blob 5f3e06c1726af56578ace73d7406b72c0299e470, which differs from the IDE repository compiler blob 7ed97ebdb58abde78571e470e5a7ac6d5e8344fd.
- Both are line-oriented command parsers, not a demonstrated complete, versioned SPP grammar and strict project validator.
- Both emit sharnou-bytecode/1. The current IDE compiler writes the absolute source path into the JSON bytecode, so identical source content in different workspaces can produce different metadata.
- The checked-in SPP source has no explicit grammar/version directive. The shared Docs/FileFormats.md lists .sharnou, .sharnouproj, .sharnoumeta and .sharnouasset as approved native extensions but does not define the .spp source-file contract. The SPP source grammar/format ownership and version header therefore remain DEFERRED pending an explicit compatibility contract.
- The controller's validate operation runs metadata conversion and SPP compilation, so validate is not read-only.

### 3.4 IDE → asset intake and host APIs

**IDE implementation**

The complete IDE main tree inspected for SIES-IDE-0.1 contains no executable adapter registry, adapter manifest loader, format-specific importer, conversion worker, cook process, dependency-aware job scheduler, or cache manager. The universal asset automation document is design material, not an implementation.

**Honour War-side scanner**

Honour War contains Tools/sharnou_asset_registry.py, blob 7084864a24ea0b17946b196f856671a17f8a31a3. It scans file extensions .gltf, .glb, .ktx2 and .avif, records sizes and SHA-256 values and writes a registry. It does not import or convert assets, qualify adapters, perform KTX2 transcoding, upload GPU resources, or produce Engine-native cooked packages. It stores an absolute resolved source path in each record. This script is outside the IDE repository and is not evidence of an IDE-owned adapter service.

**Engine-side asset source**

- AssetFormatPolicy.hpp classifies .gltf/.glb as Scene3D, .ktx2 as Texture3D and .avif as Raster2D. Its current isRuntimeAsset function returns true for all three roles, which conflicts with DEC-001/DEC-002's source-to-cooked runtime boundary.
- Ktx2Container.hpp checks the KTX2 identifier, minimum header size, width, height and level count. This is header-level validation, not full DFD/level/payload validation, Basis transcode, resource creation, or GPU upload.
- RuntimeAssetIntake.hpp contains a limited bootstrap glTF reader. It inspects JSON text for selected substrings, expects an embedded base64 buffer, constructs a fixed three-vertex/three-index geometry sample, and derives a texture path by joining the URI to the scene directory. It does not implement a general glTF accessor/buffer/mesh parser or GLB binary-container loader.
- The bootstrap URI path join has no demonstrated project-root containment check. The inspected self-test fixture uses ../textures/test.ktx2, so the final-path boundary needs an explicit security test before this route is admitted for untrusted project content.
- The inspected Engine product renderer decodes AVIF to D3D11 RGBA resources. The KTX2 path validates the header and logs a result; no KTX2 transcode or D3D11 texture upload is demonstrated in the inspected source.

**OS and process boundary**

The IDE bridge requires Windows PowerShell 5.1 x64 for compile-native. The Engine contract targets Windows 10/11 x64 and Direct3D 11. The Engine source includes Win32, D3D11, DXGI, DirectXMath and libavif interfaces. This source inventory does not establish a buildable/qualified product dependency closure. No external compiler, SDK, DCC tool or adapter download is authorized or required by this audit.

## 4. Schema and API compatibility matrix

| Contract | Mainline version / owner | Consumer or producer | Status |
|---|---|---|---|
| IDE Engine contract | sharnou-engine-contract/4, IDE | EngineBridge.ps1 | Consumed without explicit version negotiation; old exclusive-IDE authority and previous asset fields |
| Engine integration | sharnou-engine-project/2, Engine | IDE integration target | Mainline authority conflicts with DEC-005; PR #139 candidate changes authority but is unmerged |
| Honour War project | sharnou-project/2, Honour War | IDE controller | Canonical version decision recorded; field mismatch remains |
| Honour War integration | sharnou-ide-engine.integration/3, Honour War | IDE controller | IDE-side sample is schema /1; candidate target is /4 |
| IDE integration sample | sharnou-ide-engine-integration/1, IDE | IDE documentation/fixtures | Missing the asset_policy/formats objects consumed by controller |
| Legacy SPP protocol sample | sharnou-project/1, IDE | SPP/project examples | Legacy fixture only under DEC-004; migration not implemented |
| Compiled SPP bytecode | sharnou-bytecode/1, IDE/Honour War parser | Engine handoff | Output is emitted; complete producer/consumer schema qualification is absent |
| Native Sharnou source | .sharnou, Compiler | compile-native | Bounded Stage0 milestone 7A; separate from SPP and Engine C++ build |
| Shared asset-format policy | Docs/FileFormats.md | all four repositories | Current mirrors equal at old blob; four coordinated candidate mirrors equal at 3309d7b... but unmerged |

The candidate Honour War integration schema /4 and source/cooked asset fields are an explicit compatibility target. They are not consumed by the current IDE controller or current EngineBridge; those source files remain unchanged in IDE main.

## 5. Owner policy and precedence record

The Compiler PR #228 candidate decision register records:
- DEC-001: glTF/GLB are source/interchange/bootstrap scene and geometry inputs; cook to a versioned Sharnou-native runtime geometry package.
- DEC-002: KTX2 is the 3D texture input/cook container. Engine-owned validation, transcoding/format selection, mip handling, resource creation and GPU upload are distinct stages. AVIF is raster/2D/UI only.
- DEC-003: FBX/OBJ are conditional source inputs only when a Sharnou-owned importer is registered and independently qualified; none is currently established.
- DEC-004: sharnou-project/2 is canonical for new projects. V1 is explicit non-destructive import only; preserve original, emit a receipt, reject unknown majors and never silently coerce. sharnou-bytecode/1 is separate.
- DEC-005: SharnouEngine.exe is the required direct developer entry point. Sharnou-IDE is optional. Local project operations must not require GitHub authorization.
- DEC-006: the Stage0/C++ Engine build route remains a technical proof gate, not qualified.
- DEC-007: SharnouDevAgent is Engine-hosted and credentials are not to be requested in prompts, source or logs.

**Precedence result:** Engine owns runtime representation, asset cooking and GPU-resource stages. IDE is an optional authoring/migration/review client and may invoke only registered, bounded and qualified adapters. Honour War owns game content/project data and consumes the Engine project/asset contract. Compiler owns the native Sharnou language/compiler contract; its optional compile-native bridge is not the Engine build toolchain.

This precedence is an owner policy disposition, not proof that the default-branch source has adopted it. The current default branches still contain exclusive-IDE and old source/runtime asset claims. The coordinated candidate PRs specify the compatibility target but remain unmerged.

## 6. Runtime trust, permissions and failure-closed matrix

| Boundary | Present source behavior | Missing guarantee / disposition |
|---|---|---|
| Compiler checkout | Two source Git blob checks; workflow uses exact commit checkout | Local bridge does not enforce repository HEAD; commit-vs-blob policy requires IDE-0.4 |
| Compiler process | Fixed PowerShell command arguments; exit code and output file checked; separate logs | No timeout, cancellation, environment sanitization, process-tree control or JSON build receipt; IDE-0.4 |
| Compiler output | Staged output, PE verifier, replace only after verifier pass, print SHA-256 | No persistent evidence manifest linking source, compiler commit, args, verifier and output; IDE-0.4 |
| Project manifest | ConvertFrom-Json and selected property checks | No strict duplicate-key/schema/version negotiation and no full path/hash checks; IDE-0.3 |
| SPP asset path | Extension checks on texture_avif; texture_asset accepts path strings | No canonical root containment, target resolution, asset SHA-256 check or signature validation; IDE-0.3/0.6 |
| Runtime candidates | First existing path selected for launch | No trusted executable SHA-256, version/contract identity, safe candidate-root check or import-table evidence; IDE-0.5 |
| Engine process | Environment flags and forwarded command; exit code returned | No bounded timeout for run, no structured output capture/evidence bundle, no crash classification; IDE-0.5 |
| glTF/KTX2 intake | Bootstrap parser and minimum KTX2 header checks in Engine source | No full importer, cooked package, transcoder, GPU upload or path-containment qualification; Engine-side gates and IDE-0.6 |
| Asset adapters | No IDE registry/worker implementation | Unsupported adapters remain DEFERRED; IDE-0.6 |
| Host dependencies | Windows/PowerShell and Engine Win32/D3D11/libavif source dependencies declared/present | No complete product executable/import/loaded-module closure; do not infer runtime distribution from source includes |

No sandbox, process isolation or permission model is proven by the IDE source inspected here. No host-side or runtime behavior was exercised in this audit.

## 7. Findings and handoff

| ID | Finding | Disposition | Follow-up |
|---|---|---|---|
| F-01 | Product authority in current default branches conflicts with resolved DEC-005; coordinated optional-IDE PRs are unmerged | DEFER mainline adoption | Coordinate PR #7, Engine #136/#139 and Honour War #17; do not claim product completion |
| F-02 | Honour War v2 manifest and current IDE controller disagree on forbidden dependency field location | REVISE | IDE-0.3 |
| F-03 | IDE sample integration schema /1 differs structurally from Honour War schema /3; controller has no schema negotiation | REVISE | IDE-0.2 compatibility mapping consumed by IDE-0.3 |
| F-04 | SPP grammar/version/schema and v1-to-v2 migration implementation are absent; bytecode embeds absolute source path | DEFER | IDE-0.3 |
| F-05 | Local Compiler bridge enforces file blobs but not the declared repository commit; no timeout or evidence manifest | DEFER | IDE-0.4 |
| F-06 | Runtime selection is path-based and the IDE does not capture hash-bound process evidence | DEFER | IDE-0.5 |
| F-07 | IDE asset adapter registry, scheduler, converters and cook workers are absent | DEFER | IDE-0.6 |
| F-08 | Engine source only demonstrates limited glTF bootstrap and KTX2 header inspection; source classifier still labels source containers as runtime assets | DEFER | Engine asset gates and IDE-0.6 |
| F-09 | Shared current Docs/FileFormats mirrors are stale versus the four identical candidate mirrors; candidates are not merged | DEFER adoption | Coordinated contract PR review |
| F-10 | Engine C++ source/build CLI is incompatible with the pinned Stage0 Sharnou-language compiler surface | DEFER | DEC-006; existing Engine sequence, no pin change |
| F-11 | Honour War SHARNOU_FORMAT_SYNC.json contains old Engine/IDE head references and the earlier any-format/automatic-conversion policy | REVISE | Update only through a separately authorized cross-repository synchronization operation |
| F-12 | IDE and Honour War contain separate, non-identical copies of SPP controller/compiler scripts | DEFER | IDE-0.3; define one source of truth and versioned distribution/copy policy |

### 7.1 Qualified policy decisions versus unqualified implementation

The owner decisions DEC-001 through DEC-005 and DEC-007 are recorded. That resolves the product-policy questions for this audit. It does not qualify the implementation.

The following remain NOT QUALIFIED or DEFERRED:
- IDE native desktop application and editor/workspace.
- SPP v2 parser, strict validator, and non-destructive v1-to-v2 migration.
- Project dependency graph and deterministic build/job orchestration.
- Compiler local-identity enforcement and durable evidence manifest.
- Engine executable identity and runtime evidence capture.
- IDE-owned asset adapters, geometry cooker, KTX2 transcoder, GPU upload and cache.
- Debugger, profiler, native package and release artifact.
- C++ Engine build using an approved Sharnou-owned compatible toolchain.

## 8. Execution and evidence boundary

**Performed**
- Retrieved exact repository metadata, default-branch commit identities and recursive source-tree entries.
- Read the exact IDE controller, SPP compiler, EngineBridge, Compiler bridge and their contracts at the frozen IDE HEAD.
- Read the exact Engine product, asset-policy, KTX2 and runtime-intake sources at Engine main HEAD.
- Read the exact Honour War project manifest, integration contract, SPP compiler/source, asset registry and format-sync document at Honour War main HEAD.
- Read the exact pinned Compiler Stage0 and PE-verifier sources and compared the IDE pin with the Compiler default branch.
- Inspected the coordinated PR candidate refs, changed contract fields and the identical candidate shared FileFormats blob.
- Compared field paths and schema values structurally; unresolved or unmerged edges are marked DEFERRED.

**Not performed**
- No PowerShell script or Python script was executed.
- No GitHub Actions workflow was dispatched.
- No compiler, PE verifier, EngineBridge, generated executable or SharnouEngine.exe was executed.
- No runtime, GPU, asset decode/transcode, adapter or migration was run.
- No file, project contract, workflow, compiler pin or runtime source was modified.
- No external tool, SDK, compiler, adapter or toolchain was downloaded or installed.
- No PR was opened or merged.

All findings are static-source and contract findings. This audit does not establish a Windows test result, product build, native desktop application, actual asset conversion, runtime gameplay, GPU upload or release qualification.

## 9. Audit acceptance criteria review

| SIES-IDE-0.2 criterion | Result |
|---|---|
| Every dependency edge backed by exact source/contract evidence | SATISFIED |
| Schema versions compared structurally | SATISFIED; incompatibilities recorded |
| IDE-0.1 discrepancies mapped to a documented owner/compatibility decision | SATISFIED at policy level; mainline source adoption remains DEFERRED |
| One owner and IDE-consumable source/cooked asset policy | SATISFIED as DEC-001–DEC-003 and the coordinated identical candidate contract; implementation and merges remain NOT QUALIFIED |
| Compiler commit pin distinguished from blob identity | SATISFIED; local-vs-workflow enforcement gap recorded |
| Runtime path candidate distinguished from approved executable identity | SATISFIED; executable identity remains NOT QUALIFIED |
| Unsupported edges remain DEFERRED rather than inferred | SATISFIED |
| Explicit record of non-execution | SATISFIED |

**Audit report disposition requested:** ACCEPT — SIES-IDE-0.2 contract/dependency inventory only. This is not acceptance of any implementation capability. Subsequent implementation work must use separately scoped exact-head milestones and their own evidence gates.

## 10. Governing references

- SIES-IDE-0 umbrella audit plan: issue #4.
- SIES-IDE-0.1 source/capability inventory: Docs/Audits/SIES-IDE-0.1-Source-Capability-Inventory.md, report blob 805d5bc4be67ec140ceaa0ab6e56e7571c834ae0.
- SIES-IDE-0.1 acceptance review: issue #5, closed after exact-tree/blob reconciliation.
- Owner policy record and coordinated candidate mirrors: Sharnou-Compiler PR #228, Sharnou-IDE PR #7, Sharnou-Engine PR #139 / #136, Honour-War PR #17.
