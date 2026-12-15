# IDE-SPP-01 repository implementation boundary

**Milestone:** #9 — IDE-SPP-01  
**Implementation branch:** implementation/ide-spp-01-strict-project-contract  
**Base source:** ae596680806e7534feddd0889150874fb32fee49  
**Disposition:** IMPLEMENTATION CANDIDATE / WINDOWS EXECUTION AND INDEPENDENT EVIDENCE REVIEW REQUIRED.

## What this work implements

This repository-side candidate adds:

- a bounded strict UTF-8 JSON reader that rejects BOMs, invalid UTF-8, duplicate object keys, malformed escapes/surrogates, invalid number grammar, trailing data, trailing commas and excessive input/depth/string size;
- strict structural validation for the currently identified sharnou-project/2 base and PR17 candidate field profiles;
- a separately versioned sharnou-bytecode/1 contract;
- a tokenizer and bounded SPP operation parser with quoted strings/comments, arity checks, invariant numeric parsing, path containment and optional referenced-asset hash verification;
- canonical bytecode that stores project-relative source paths and source SHA-256, not absolute workspace paths;
- atomic output publication that preserves an existing output until the replacement is completely generated;
- an explicit, deliberately narrow sharnou-project/1 schema-label-only migration profile and receipt.

## Important migration limitation

No authoritative historical sharnou-project/1 source manifest or field-mapping contract was found in the examined current project inputs. This candidate therefore supports only a conservative v1 profile whose complete document already satisfies the v2 structural contract after changing the schema identifier. It maps only the schema field, adds no defaults, preserves the original bytes, and rejects any other unknown v1 structure.

This does **not** establish compatibility with every historical v1 project. Broader migrations must remain DEFERRED until the actual legacy schema versions and source fixtures are inventoried and mapped explicitly.

## Input fixture provenance

- honour-war-main-project-v2.json is a repository fixture copied from the Honour War main-branch project manifest observed with blob SHA-1 e6f34b36c552c08108f36343a177c6004f970e47.
- honour-war-pr17-project-v2.json is a compatibility-shape fixture reconstructed from the project-manifest changes in draft Honour War PR #17. It exercises the optional-IDE/standalone-player launch fields and the source-versus-cooked asset policy fields introduced by that candidate. It is a fixture derived from the published PR diff, not proof that PR #17 is merged or that the fixture is byte-identical to the PR head file.
- project-v1-schema-label-profile.json is a synthetic fixture for the narrow schema-label-only migration profile. It is not presented as a recovered historical user project.
- The .avif test payload is opaque fixture bytes used only to test referenced-file existence, byte length and SHA-256. It is not an AVIF image and is never presented as an authored asset or decoder test.

## Critical executable and process boundary

This milestone's PowerShell implementation is repository-side reference/validation tooling and a Windows PowerShell 5.1 regression harness only.

It does **not**:

- create SharnouIDE.exe or SharnouCompiler.exe;
- create any other product executable;
- establish an in-process native IDE or Compiler implementation;
- qualify PowerShell as a shipped Engine runtime;
- prove that these PowerShell functions are embedded in SharnouEngine.exe;
- qualify SPP runtime execution, Engine execution, game compilation or final product packaging.

The eventual production implementation must be expressed through the accepted Sharnou-native Compiler/Engine route and invoked in-process by SharnouEngine.exe. That is a separate Engine integration and qualification task governed by #83/#88/#89/#76 and IDE-INTEGRATION-01 (#17).

## Test evidence

tests/Test-ProjectProtocol.ps1 is intended to run on Windows Server 2022 under 64-bit Windows PowerShell 5.1. The workflow .github/workflows/ide-spp-01-windows.yml uploads the raw log and machine-readable test report for exact-head inspection.

A green workflow is not by itself acceptance. Review the exact tested commit, report, raw log, input hashes, failed/negative case outcomes, and any artifact contents. Until those outputs are inspected, the result remains NOT QUALIFIED.


## Exact-head Windows evidence — 2026-12-16

**Tested source HEAD:** \`cd3f66e90fb511cbff726b586584e14acf30e5e1\`  
**Workflow:** [Windows run 49673951853](https://github.com/Sharnou/Sharnou-IDE/actions/runs/49673951853) — completed SUCCESS.  
**Environment:** Windows Server 2022 build 20348, x64, Windows PowerShell 5.1.20348.5773.  
**Artifact:** ID \`16942242024\`, \`ide-spp-01-windows-evidence.zip\`, 3,984 bytes.  
**SHA-256:** \`ef0991e15845096c1ec2dac40e89adc07e91ca60e6a0f80171df8bc7499e35da\`.

The artifact was downloaded. Its recomputed ZIP SHA-256 matched the GitHub artifact digest; ZIP CRC/integrity validation passed. The two machine-readable reports and raw log were opened and inspected.

- Base regression: **37 PASS / 0 FAIL**.
- Extended regression: **6 PASS / 0 FAIL**.
- Combined: **43 PASS / 0 FAIL**.
- The actual Honour War \`Tools/SharnouIDE/project/full-game.spp\` source was copied byte-for-byte into the fixture. The original Honour War blob SHA-1 is \`112b256a48bc1b6578511c9cb806cca0fdafcb7c\`; the IDE fixture has the same Git blob SHA-1. The test compiled all 22 declared operations to \`sharnou-bytecode/1\`, preserving the canonical relative source path.
- The Honour War main project fixture corresponds to current manifest blob SHA-1 \`e6f34b36c552c08108f36343a177c6004f970e47\`.
- The PR #17 fixture is a derived compatibility-shape fixture reconstructed from the draft PR diff; it is not represented as the byte-identical PR-head manifest.
- Junction/reparse-point tests rejected an SPP source reached through a linked directory and an asset reached through a linked directory.
- The cross-workspace test produced byte-identical bytecode for the same source and inputs.
- The asset test showed that the generated bytecode asset SHA-256 changes when the referenced bytes change. This is identity binding, not proof of a declared-hash mismatch rejection path.

## Remaining qualification gaps

**Disposition: REVISE / PARTIAL — NOT ACCEPTED.**

1. The only v1 migration fixture is synthetic and exercises a schema-label-only conversion. No authoritative historical \`sharnou-project/1\` field inventory or legacy project fixture has been established. Full known-field migration mapping and realistic legacy compatibility remain DEFERRED.
2. The project and bytecode JSON Schema files are present and their JSON syntax is parsed, but the tests do not invoke an independent JSON Schema 2020-12 validator. The PowerShell structural validator and schema definitions have not yet been independently cross-validated against the complete formal schema semantics.
3. Project manifests currently do not provide an authoritative expected asset SHA-256 declaration for the SPP asset references. The candidate records observed asset hashes and tests content-change invalidation; a declared expected-hash mismatch rejection contract remains unimplemented.
4. The SPP parser/bytecode format covers only the explicitly implemented operations in this candidate. It does not execute the bytecode in SharnouEngine.exe or prove game generation, asset cooking, rendering, or native game compilation.
5. The implementation is PowerShell repository-side tooling and regression logic. It is not the native in-process Engine-hosted IDE/Compiler implementation. No Engine executable integration was performed.

Therefore the 43/43 test result qualifies only the tested repository-side candidate at the exact source HEAD and the bounded cases listed above. It does **not** make IDE-SPP-01 fully ACCEPTED, does not qualify SharnouEngine.exe, and does not close #83/#88/#89/#76 or IDE-INTEGRATION-01 (#17).


## Superseding exact-branch-head rerun — 2026-12-16

The document/evidence trigger was added to the workflow, and the same regression suite was rerun against the then-current branch HEAD.

- **Exact tested HEAD:** \`54ec3e2912ad778985ca700142ba831b55c280b7\`.
- **Run:** [49674160196](https://github.com/Sharnou/Sharnou-IDE/actions/runs/49674160196) — completed SUCCESS.
- **Windows host:** Windows Server 2022 build 20348, x64; Windows PowerShell 5.1.20348.5773.
- **Artifact:** ID \`16943540332\`, 3,983 bytes.
- **Artifact SHA-256:** \`5274d016c42e271c52667ace5de77c469248454c20797323821d54a989ee250a\`.

The final artifact was downloaded. Its recomputed ZIP SHA-256 matched the reported GitHub artifact digest; ZIP CRC/integrity checks passed. Both JSON reports were opened and inspected:

- Base regression: **37 PASS / 0 FAIL**.
- Extended regression: **6 PASS / 0 FAIL**.
- Combined: **43 PASS / 0 FAIL**.

This exact-head rerun supersedes the earlier run/artifact identities above. It does not change the qualification limitations or the **REVISE / PARTIAL — NOT ACCEPTED** disposition.


## Final repository checkpoint — superseding exact-head evidence (2026-12-16)

**Exact tested branch HEAD:** \`408b3ebf293eb6d729562c14d769e11ae4f7d2cb\`  
**Workflow:** [49676973845](https://github.com/Sharnou/Sharnou-IDE/actions/runs/49676973845) — completed SUCCESS.  
**Windows host:** Windows Server 2022 build 20348, x64, Windows PowerShell 5.1.20348.5773.  
**Evidence artifact:** ID \`16943263010\`, archive size 6,730 bytes.  
**GitHub artifact SHA-256:** \`4ae1eec0e1de4ab3cb05eb0efab9633b0f10990ca9f40d52000f96d6635ea411\`.

The artifact was downloaded and inspected. ZIP CRC/integrity checks passed; the recomputed outer archive SHA-256 matched GitHub's reported digest. All three machine-readable reports and the raw Windows log were opened and inspected. All reports bind to the same exact source commit and record Windows Server 2022 / PowerShell 5.1 / x64.

| Regression suite | Result |
|---|---:|
| Base repository Project/JSON/SPP | 37 PASS / 0 FAIL |
| Extended grammar/asset integrity | 13 PASS / 0 FAIL |
| Project/v1/bytecode/service schemas and migration | 21 PASS / 0 FAIL |
| **Total** | **71 PASS / 0 FAIL** |

The final suite includes exact historical fixture/blob comparisons, both explicit v1 migration profiles, deterministic repeated migrations and receipts, original-byte preservation, formal in-scope schema validation, service request/response fixtures, SPP grammar prologue/version rejection, declared asset SHA-256 match/mismatch, missing-file rejection, bytecode binding, and compilation of all 22 operations in the actual Honour War full-game SPP source fixture.

### Final disposition boundary

**Repository Project/SPP implementation candidate: 71/71 bounded Windows assertions pass; READY FOR REPOSITORY-LEVEL DISPOSITION REVIEW.**

This is not a claim of full generic JSON Schema 2020-12 engine conformance: the checked-in evaluator is a focused, fail-closed in-repository evaluator for the keywords used in the Sharnou contracts. The formal schemas and in-scope fixture relationships pass that evaluator.

This result does not qualify the Engine process or shipped product. The PowerShell implementation is repository reference/test tooling. The service contract is a versioned data/API envelope and is not a native C ABI, function table, or evidence of same-process execution. The generated bytecode is not run by \`SharnouEngine.exe\`. No native Engine IDE/Compiler implementation has been built or integrated; no final Engine executable, import closure, loaded-module evidence, game-generation, asset-cooking, renderer or gameplay acceptance is inferred.

The native product integration remains **DEFERRED to IDE-INTEGRATION-01 (#17)** and the controlling Engine/Compiler prerequisites #83/#88/#89/#76/#95. Engine #101/#102 must remain authoritative for workspace and permissions, with #118 owning the Creator Workbench shell.

The Honour War full-game SPP fixture matches a separate Honour-War feature branch. That branch is not merged; the Honour War default branch is not claimed to have been modified.

**No PR was opened or merged, no release was created, and no product executable was emitted by IDE-SPP-01.**


## Final exact-head regression after CI trigger-boundary update — 2026-12-16

This is the final superseding repository-source test identity. The workflow was narrowed to source, contracts, tests and its own definition; documentation-only edits no longer trigger a product-code regression run.

- **Exact tested HEAD:** \`ceeb0ce837a38eac4aca3bfeed044fc3bde9dc73\`.
- **Workflow:** [49677516615](https://github.com/Sharnou/Sharnou-IDE/actions/runs/49677516615) — completed **SUCCESS**.
- **Host:** Windows Server 2022 build 20348, x64, Windows PowerShell 5.1.20348.5773.
- **Artifact:** ID \`16944877644\`, 6,727 bytes.
- **Artifact SHA-256:** \`becae414880b84ad72eb12f2657007d602b32ed0d81481c16f96c4e5a35fc93a\`.

The final archive was downloaded. Its recomputed SHA-256 exactly matched the GitHub artifact digest and ZIP CRC/integrity validation passed. All three JSON reports and the raw Windows log were opened and inspected. Each report records the exact tested HEAD \`ceeb0ce...\`, branch ref, Windows runner image, OS, PowerShell version and x64 process architecture.

- Base: **37 PASS / 0 FAIL**.
- Extended: **13 PASS / 0 FAIL**.
- Schema/migration/service-contract: **21 PASS / 0 FAIL**.
- Total: **71 PASS / 0 FAIL**.

This final run supersedes the earlier tested commit and artifact identifiers in this document. Repository scope and native integration exclusions are unchanged: the Project/SPP repository substrate is tested; native \`SharnouEngine.exe\` integration, in-process service execution and final Engine PE/import/load closure remain separate #17 and Engine-gated work.
