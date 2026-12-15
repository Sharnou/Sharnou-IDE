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
