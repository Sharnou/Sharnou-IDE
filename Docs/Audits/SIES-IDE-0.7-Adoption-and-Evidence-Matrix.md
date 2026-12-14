# SIES-IDE-0.7 — Adoption and Evidence Matrix

**Audit date:** 2026-12-15  
**Repository:** Sharnou/Sharnou-IDE  
**Reference baseline:** IDE main \`ae596680806e7534feddd0889150874fb32fee49\`  
**Read-only audit package:** SIES-IDE-0.1 report commit \`647ecb1927c8607b504680dfbba976d1854bce8b\`; SIES-IDE-0.2 report commit \`727fc5f6177960d377b2d654cdee79efbe573e59\`  
**Disposition:** ADOPTION MATRIX RECORDED — product implementation remains separately gated.

## 1. Disposition vocabulary

- **IMPLEMENTED-LIMITED:** source exists for the stated bounded behavior; production capability is not implied.
- **PARTIAL:** source exists but does not satisfy the complete contract.
- **DECLARED-ONLY:** documentation or a contract describes the behavior, but no corresponding implementation was found in the audited IDE tree.
- **ABSENT:** no implementation was found in the audited IDE tree.
- **CROSS-REPOSITORY BLOCKED:** required behavior depends on an unaccepted or unqualified Compiler, Engine, or Honour War boundary.
- **DEFER:** evidence is insufficient or implementation depends on a prior gate.
- **EXCLUDE:** the behavior is intentionally outside the IDE boundary.

These are technical dispositions, not owner attestations or signatures. A source file, green policy workflow, plan, fixture or candidate PR is not evidence of production qualification.

## 2. Exact source boundary

The audited IDE tree is frozen at \`ae596680806e7534feddd0889150874fb32fee49\`, tree \`36f10a6a7775776873776046b0c7e452cea9074f\`. Its complete recursive tree contains 23 tracked blobs. The full path/blob register and exact source findings are in the SIES-IDE-0.1 report.

The cross-repository contract graph, exact schema mappings, process edges, asset/host boundaries and candidate-vs-mainline distinction are in the SIES-IDE-0.2 report. This matrix does not replace either report.

## 3. Requirements and capability matrix

| ID | Requirement / capability | Observed disposition | Evidence boundary | Owning follow-up |
|---|---|---|---|---|
| IDE-REQ-001 | Canonical Honour War identity | IMPLEMENTED-LIMITED | Current controller checks selected identity fields; no complete strict schema contract | IDE-SPP-01 |
| IDE-REQ-002 | Strict JSON decoding and validation | ABSENT | No duplicate-key, invalid UTF-8, BOM, malformed Unicode, comments/trailing-comma or unknown-field corpus | IDE-SPP-01 |
| IDE-REQ-003 | Canonical \`sharnou-project/2\` validation | PARTIAL | Policy decision recorded; current controller does not structurally validate the full v2 schema | IDE-SPP-01 |
| IDE-REQ-004 | Deterministic non-destructive \`sharnou-project/1\` to \`/2\` migration | ABSENT | DEC-004 requires it; no qualified migration implementation or receipt | IDE-SPP-01 |
| IDE-REQ-005 | Versioned SPP source grammar | ABSENT | Existing parser is line-oriented; no normative grammar/version or adversarial corpus | IDE-SPP-01 |
| IDE-REQ-006 | Deterministic \`sharnou-bytecode/1\` output | PARTIAL | Bytecode emitted, but absolute source path causes workspace-dependent metadata | IDE-SPP-01 |
| IDE-REQ-007 | Stable IDs, project graph and reference validation | DECLARED-ONLY | Architecture describes graph synchronization; no graph resolver in IDE tree | IDE-CORE-01 |
| IDE-REQ-008 | Dependency-aware build planner and incremental rebuild | DECLARED-ONLY | No dependency DAG, invalidation model or content-hash build planner | IDE-CORE-01 |
| IDE-REQ-009 | Durable job scheduler and worker lifecycle | ABSENT | No IDE queue, cancellation, retry, idempotency or persisted job state | IDE-CORE-01 |
| IDE-REQ-010 | Atomic build output publication and last-known-good recovery | PARTIAL | Native compiler bridge stages PE output; SPP/project build pipeline has no equivalent complete build transaction | IDE-CORE-01 |
| IDE-REQ-011 | Native authoring shell, editor and workspace | ABSENT | No native GUI source/application or \`SharnouIDE.exe\` | IDE-EDITOR-01 |
| IDE-REQ-012 | Compiler-aware language services | ABSENT | No syntax tree/semantic index, navigation, completion or structured diagnostics service | IDE-LANG-01 |
| IDE-REQ-013 | IDE-owned registered asset adapter registry | ABSENT | No adapter loader, capability manifest or adapter provenance registry | IDE-ASSET-01 |
| IDE-REQ-014 | Geometry source intake and Sharnou-native cook | CROSS-REPOSITORY BLOCKED | DEC-001 policy is recorded; Engine has only limited bootstrap glTF path; no qualified general importer/cooker | IDE-ASSET-01 + Engine asset gates |
| IDE-REQ-015 | KTX2 validation/transcode/resource/GPU stages | CROSS-REPOSITORY BLOCKED | Engine header check exists; full payload validation, Basis transcode, resource creation and GPU upload are not qualified | IDE-ASSET-01 + Engine asset gates |
| IDE-REQ-016 | AVIF raster/2D/UI processing | PARTIAL | Engine source includes AVIF decode path; IDE has no qualified AVIF adapter/cook service | IDE-ASSET-01 + Engine asset gates |
| IDE-REQ-017 | FBX/OBJ import | EXCLUDE until qualification | DEC-003 requires a registered Sharnou-owned importer; none is established | IDE-ASSET-01 |
| IDE-REQ-018 | Source preservation and hash-bound cook receipts | DECLARED-ONLY | Policy describes immutable sources and hashes; no IDE cooker/receipt pipeline | IDE-ASSET-01 |
| IDE-REQ-019 | Native compiler bridge source pin | IMPLEMENTED-LIMITED | Workflow pins commit; local bridge validates two Git blob IDs, not repository HEAD | IDE-COMPILER-01 |
| IDE-REQ-020 | Compiler process timeout, cancellation and structured evidence | ABSENT | Bridge lacks bounded timeout/process-tree control and build evidence manifest | IDE-COMPILER-01 |
| IDE-REQ-021 | C++ Engine build using the Sharnou-owned compiler route | CROSS-REPOSITORY BLOCKED | DEC-006 remains NOT QUALIFIED; current Stage0 Sharnou-language CLI is not the C++ Engine compiler CLI | Existing Engine sequence; no external compiler substitution |
| IDE-REQ-022 | Approved Engine runtime discovery and identity | PARTIAL | IDE bridge selects first existing path; no approved executable hash/version record | IDE-RUNTIME-01 |
| IDE-REQ-023 | Runtime process capture and evidence bundle | ABSENT | No structured stdout/stderr, crash state, executable-bound evidence manifest or reproducible bundle | IDE-RUNTIME-01 |
| IDE-REQ-024 | Engine self-test, runtime-test and gameplay proof distinction | PARTIAL | Commands are forwarded; no IDE evidence model distinguishing static checks, self-test, runtime test and gameplay | IDE-RUNTIME-01 |
| IDE-REQ-025 | Diagnostics and issue navigation | PARTIAL | Basic console errors/logs exist; no stable diagnostic schema or workspace panel | IDE-LANG-01 / IDE-EDITOR-01 |
| IDE-REQ-026 | Durable workspace, graph and job persistence | ABSENT | File output exists; no versioned workspace/job database and recovery model | IDE-CORE-01 |
| IDE-REQ-027 | Debugger | ABSENT | No debug metadata protocol, breakpoints, stepping, call stack or locals | IDE-DEBUG-01 |
| IDE-REQ-028 | CPU/GPU/memory profiler | ABSENT | No IDE profiler or trace workflow | IDE-DEBUG-01 |
| IDE-REQ-029 | Automated tests and adversarial fixtures | PARTIAL | Existing Windows workflow covers a synthetic path fixture and a bounded compiler bridge fixture only | All implementation milestones |
| IDE-REQ-030 | Native IDE packaging and release delivery | ABSENT | No native IDE executable, package, installer or published release | IDE-PACKAGE-01 |
| IDE-REQ-031 | Optional IDE / direct Engine product boundary | CROSS-REPOSITORY BLOCKED | DEC-005 is recorded; IDE/Engine/Honour War candidate PRs remain unmerged | Coordinated PR review; implementation must not make IDE mandatory |
| IDE-REQ-032 | External toolchain and adapter download prohibition | IMPLEMENTED-LIMITED | Policy scanner and contracts reject selected toolchains/download paths; this is not a general process sandbox | IDE-COMPILER-01 / IDE-ASSET-01 |

## 4. Global safety and architecture constraints

1. The required installed developer entry point is \`SharnouEngine.exe\`. Sharnou-IDE is optional; no workflow may make IDE presence or GitHub authorization a prerequisite for direct Engine launch or local project operation.
2. Honour War remains the canonical project with ID \`honour-war\`. \`sharnou-project/2\` is canonical for new projects; \`sharnou-project/1\` is legacy import only through explicit deterministic non-destructive migration. \`sharnou-bytecode/1\` remains separate.
3. GLTF/GLB are geometry/scene source and bootstrap inputs, not final active runtime geometry. Cooked geometry is a versioned Sharnou-native package. KTX2 is a 3D texture input/cook container; Engine-owned validation, transcode, mip/color-space, resource and GPU upload stages remain distinct. AVIF is raster/2D/UI only. FBX/OBJ stay excluded from active conversion until a Sharnou-owned importer is independently qualified.
4. No external compiler, assembler, linker, build system, SDK, third-party engine, DCC package or adapter may be downloaded/installed to bypass an incomplete Sharnou-owned implementation.
5. The actual final executable's import table and loaded-module evidence determine the product dependency boundary. Source includes, contracts and compiler flags do not substitute for executable inspection.
6. Never promote an implementation because a plan, document, sample, policy scan or partial fixture claims it. Every milestone needs exact-head tests and reproducible evidence; unknown/incomplete results remain DEFER.

## 5. Implementation sequence

| Sequence | Milestone | Prerequisite | Intended result |
|---|---|---|---|
| 1 | IDE-SPP-01 | SIES-IDE-0.1 and 0.2 accepted | Strict project v2 validator, explicit v1 migration, versioned SPP grammar/bytecode and adversarial tests |
| 2 | IDE-CORE-01 | IDE-SPP-01 accepted | Workspace model, dependency DAG, durable scheduler, deterministic incremental build and atomic publication |
| 3 | IDE-COMPILER-01 | Compiler pin/source compatibility contract reconciled | Local checkout identity enforcement, bounded process control, verifier linkage, durable build evidence |
| 4 | IDE-RUNTIME-01 | Engine executable and product contract identity exist | Engine candidate trust, process capture and executable-bound runtime evidence |
| 5 | IDE-ASSET-01 | Engine source/cooked package contract and adapter API frozen | Qualified adapters, source preservation, cook receipts, cache and distinct KTX2/GPU stages |
| 6 | IDE-LANG-01 | SPP/Compiler grammar and diagnostic protocol stable | Compiler-aware diagnostics, symbol/navigation/language services |
| 7 | IDE-EDITOR-01 | Product architecture and user-interface boundary stable | Optional native authoring client, workspace/editor/asset/diagnostics surfaces |
| 8 | IDE-DEBUG-01 | Debug metadata and runtime instrumentation available | Debugger, CPU/GPU/memory profiler |
| 9 | IDE-PACKAGE-01 | Optional-client deployment decision and reproducible build route | Verified optional IDE package/release; no new mandatory installed application |

This ordering does not authorize changing the Engine build sequence or bypassing its Compiler/ABI gates. Asset and runtime work may advance only within the qualified interfaces; the IDE cannot declare Engine-owned cooking or GPU upload complete from IDE-side checks.

## 6. Audit disposition

- SIES-IDE-0.1: ACCEPT — exact-head source/capability inventory only; issue #5 closed.
- SIES-IDE-0.2: ACCEPT — contract/dependency graph audit only; issue #6 closed.
- SIES-IDE-0.7: this matrix records the adoption state and implementation handoff. Product capabilities listed as ABSENT, PARTIAL, DECLARED-ONLY or CROSS-REPOSITORY BLOCKED are not accepted.
- Contributor/agent read-first operating rules are a separate documentation change and are not silently claimed complete by this matrix.

No source, workflow, contract, compiler or runtime was modified or executed by this adoption matrix.
