# Sharnou IDE — next milestone sequence and native integration gates

**Programme:** IDE-PROD-0 (#8)  
**Product process:** `SharnouEngine.exe`  
**Standalone game product:** `GameName.exe`  
**IDE source repository:** `Sharnou/Sharnou-IDE`  
**Current repository candidate:** `implementation/ide-spp-01-strict-project-contract`  
**Exact repository test HEAD:** `408b3ebf293eb6d729562c14d769e11ae4f7d2cb`

## 1. Non-negotiable product boundary

The IDE and Compiler repositories remain independently maintained source/contract/test/evidence repositories. That does not authorize independent product processes.

The shipped developer application is `SharnouEngine.exe`; it owns the workbench shell and hosts the qualified IDE and Compiler services in-process. A standalone exported game is a separate `GameName.exe`. No `SharnouIDE.exe`, `SharnouCompiler.exe`, IDE launcher, language server, compiler helper, IDE daemon, compiler process, PowerShell product host or separately installed IDE package is permitted.

A repository milestone qualifies only its declared repository scope. It cannot prove native Engine integration unless the actual Engine build, running process, service calls and shipped binary are inspected. SHA-256 binds content; it does not replace runtime or build evidence.

## 2. Current checkpoint — IDE-SPP-01 (#9)

The repository-level Project/SPP candidate is bounded and Windows-tested:

- Strict project JSON reader and v2 structural validation.
- Two exact, recovered Honour War v1 adapters with deterministic non-destructive migration and receipts.
- Versioned `sharnou-spp/1` grammar.
- Deterministic `sharnou-bytecode/1` with relative paths and source/content identity.
- Declared asset SHA-256 match/mismatch handling.
- Read-only validation, atomic publication and last-known-good output preservation.
- Versioned Project/SPP request/response data schema.
- Windows Server 2022 / PowerShell 5.1 exact-head suite: 37 base + 13 extended + 21 schema/migration/service cases = **71 PASS / 0 FAIL**.

Exact evidence: [Windows run 49676973845](https://github.com/Sharnou/Sharnou-IDE/actions/runs/49676973845), source HEAD `408b3ebf293eb6d729562c14d769e11ae4f7d2cb`, artifact ID `16943263010`, SHA-256 `4ae1eec0e1de4ab3cb05eb0efab9633b0f10990ca9f40d52000f96d6635ea411`.

This qualifies only the bounded repository candidate. The service schema is not an ABI, the PowerShell implementation is not product code, and the bytecode is not executed by `SharnouEngine.exe`. #9's acceptance has therefore been corrected to stop at the repository contract and test boundary. Native integration is exclusively in #17.

## 3. Cross-repository prerequisites — do these before claiming native IDE functionality

These are existing controlling gates; do not create duplicate replacement issues.

| Existing gate | Required outcome | Why it gates the IDE |
|---|---|---|
| Engine #119 — baseline truth reconciliation | Re-pin Engine source, correct conflicting legacy product claims and publish exact source-to-product truth table. | Defines what Engine actually owns and what is not yet implemented. |
| Engine #83 — Compiler/Engine language and build-contract proof | Resolve the actual language/CLI mismatch through Sharnou-owned evidence. | The pinned Sharnou Compiler is a Sharnou-language compiler; the Engine build path expects a C++-accepting driver. A compatible native route cannot be assumed. |
| Engine #88 — native FFI/ABI inventory | Independent exact-source review of calling conventions, pointer/record/COM capabilities and unsupported areas. | IDE-to-Engine and IDE-to-Compiler native calls need a qualified ABI, not a JSON declaration alone. |
| Engine #89 — native Engine vertical slice | Prove an actual Sharnou-native Engine build/runtime slice after its prerequisites. | Establishes whether the accepted language/compiler route can host the real product subsystem. |
| Engine #76 — product build and binary closure | Build exact Engine source with approved Sharnou route; inspect final EXE imports and shipped modules. | Product integration cannot be accepted without an actual final Engine binary. |
| Engine #95 — runtime dependency contract | Reconcile actual import/load closure and clean-host constraints. | Proves no forbidden sidecar/runtime is introduced. |
| Engine #101 — native workspace | Qualify project-root authority, safe folder intake, checkpoint/journal and atomic writes. | IDE must consume one Engine-owned workspace authority. |
| Engine #102 — permissions and sandbox | Qualify capabilities, path permissions, network and auditable action policy. | Project validation, migration, file writes and build actions must obey Engine policy. |
| Engine #118 — Creator Workbench | Qualify the Engine-owned application shell/dashboard and editor host. | IDE components must integrate into one host rather than create a second shell. |

**Known critical blocker:** Engine #83 currently records the mismatch between Stage0's Sharnou-language input/CLI and the Engine build script's C++ source/driver expectations. Do not pass C++ through Stage0, place an arbitrary AMD64 PE in the tool path, or substitute MSVC/Clang/MinGW/CMake. If no accepted Sharnou-native route exists yet, the native product work remains DEFERRED while the capability gaps are qualified.

## 4. IDE milestone dependency sequence

All numbers below are the existing Sharnou-IDE issues under #8. Their source components stay in the IDE repository; production execution stays inside `SharnouEngine.exe`.

### Stage A — Repository contracts and Engine authorities

**#9 — IDE-SPP-01: repository Project/SPP substrate**

Repository scope is implemented and the exact bounded regression suite passed. Close only after the repository-level evidence/disposition review. This is not a native-integration milestone.

**Parallel Engine foundations:** complete #119 truth reconciliation; advance #83 → #88 → #89 → #76 as their declared dependencies permit; separately qualify #95; implement #101 and #102. The IDE must not create parallel workspace, checkpoint, permission or sandbox authorities.

### Stage B — Native service foundations

**#10 — IDE-CORE-01: Engine-hosted workspace model, dependency graph and job orchestration**

Consumes Engine #101 workspace/checkpoint and #102 permissions. Qualify canonical workspace identity, project-relative DAG nodes, stable cache keys, content-hash invalidation, bounded in-process workers, cancellation, timeout, retries, durable job evidence and crash-safe output publication. No separate job-runner process.

**#11 — IDE-COMPILER-01: Engine-hosted Compiler service**

Own the IDE-facing service consumer and compatibility fixtures while the Compiler repository owns the compiler implementation. Pin exact Compiler commit/source blobs and service version. Do not invent compiler APIs or treat an executable-format check as proof of language/CLI compatibility. Actual in-process Compiler calls remain blocked until #83/#88/#89 and the accepted Engine build route qualify them.

**#12 — IDE-RUNTIME-01: Engine runtime access and game-process capture**

IDE operations against the Engine itself must be in-process. Separate operation classes for contract validation, Engine self-test, bounded runtime test, interactive preview and exported `GameName.exe` launch. Only the explicitly approved standalone game target may be a separate process. Require Engine #76/#95/#96 identity and runtime evidence before product claims.

**#13 — IDE-ASSET-01: asset adapter registry and Engine-owned cook orchestration**

Implement registry, intake policy, provenance, validation and in-process job orchestration only. Preserve source bytes and validate file content, path, hashes and adapter identity. Engine owns final geometry cooking, texture/resource creation and GPU upload. FBX/OBJ stay excluded until a Sharnou-owned importer independently qualifies; AVIF remains raster/2D/UI only.

### Stage C — Language and authoring surfaces

**#14 — IDE-LANG-01: Compiler language services**

Depends on #9's grammar and #11's accepted native Compiler service. Build diagnostics, syntax/semantic services, navigation and completion only where the exact Compiler frontend exposes qualified behavior. Editor and build diagnostics must agree for identical source and Compiler identity.

**#15 — IDE-EDITOR-01: native authoring interface**

Depends on #10 workspace, #11 Compiler service, #14 language services and Engine #118 Creator Workbench. Deliver project browser, editing, tabs, search, asset browser, properties, diagnostics, output and console as host-integrated surfaces. Do not duplicate the Creator Workbench shell.

**#16 — IDE-DEBUG-01: debugger, profiler and trace integration**

Depends on qualified Compiler debug metadata and Engine runtime instrumentation. Distinguish measurements from inside the Engine host from observations of a separate exported `GameName.exe`. Every trace binds source, executable hash, Compiler/Engine versions, hardware/driver and measurement method.

### Stage D — Aggregate product integration

**#17 — IDE-INTEGRATION-01: reproducible Engine-hosted IDE subsystem integration**

This is the sole native-integration acceptance gate. It starts only after applicable IDE components and Compiler/Engine prerequisites qualify.

It must freeze exact Engine/IDE/Compiler source HEADs, all component blobs, integration/service versions and build configuration; publish a deterministic component manifest; prove the included code is reachable from the actual Engine product build; run actual service calls inside the `SharnouEngine.exe` process; record process/module observation; prove no prohibited child/helper executable; inspect final EXE and every shipped module; derive PE imports and runtime-loaded-module closure from actual binaries; and reproduce exact sizes/SHA-256 independently.

A green IDE-only test workflow, schema, manifest or source declaration does not satisfy #17. A successful Engine build claim without the final executable and import/load evidence does not satisfy #17 either.

## 5. Qualification rules for every milestone

- Exact candidate HEAD, source files, contracts, workflow, test report and raw output are pinned together.
- Positive and negative paths are exercised on the required Windows host; stale/unknown/incomplete evidence remains DEFER.
- Verify every reported artifact digest and inspect downloaded artifact contents; do not rely on a summary line.
- No default-branch promotion, PR merge, release, product acceptance or milestone advancement based solely on a plan, schema, fixture, compile-only result or green unrelated workflow.
- Native product claims require actual Engine build reachability, in-process runtime observation and final executable/module evidence.
- Accepted outcomes remain ACCEPT / REVISE / DEFER / EXCLUDE. Passing a repository subgate does not advance its native integration gate automatically.

## 6. Immediate next operation

1. Complete the repository-only #9 evidence review and disposition.
2. Re-pin and continue Engine #119, #83 and #88; resolve the source-language/ABI/build route rather than bypassing it.
3. Advance Engine #101/#102 workspace/security contracts; then begin #10 against those exact interfaces.
4. Keep #11/#12 and all downstream native-dependent behavior DEFERRED until the Compiler/Engine native route and actual product build are qualified.
5. Use #17 as the final aggregate proof. Do not create a second IDE executable or a duplicate integration milestone.
