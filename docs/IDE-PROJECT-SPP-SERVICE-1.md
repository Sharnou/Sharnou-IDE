# IDE Project/SPP service contract — v1

**Contract:** `sharnou-ide-project-spp-message/1`  
**Service identity:** `SHARNOU_IDE_PROJECT_SPP`  
**Contract version:** `1.0.0`  
**Schema:** `contracts/ide-project-spp-service-1.schema.json`

## Purpose

This is the language-neutral data contract for the IDE Project/SPP subsystem when called directly by the SharnouEngine.exe host. It defines request, response, diagnostic and content-identity envelopes shared by the IDE repository and the Engine integration owner.

It is a data/API contract, not a C ABI, C++ header, function-table layout, implementation, or evidence that the service currently exists inside SharnouEngine.exe. The actual native calling convention, memory ownership, binary compatibility, exception boundary, re-entrancy and lifecycle rules must be reconciled with the accepted Engine and Compiler interfaces under IDE-INTEGRATION-01 (#17).

## Operations

The service exposes four logical operations:

| Operation | Purpose | Request inputs |
|---|---|---|
| `CAPABILITIES` | Return supported project/SPP schema, grammar and bytecode versions. | Request identity only. |
| `VALIDATE_PROJECT` | Read and validate one project manifest without writing. | Engine workspace token, project ID and relative manifest path. |
| `MIGRATE_PROJECT_V1_TO_V2` | Apply one exact registered legacy adapter without modifying original bytes. | Engine workspace token, project ID, source and output relative paths. |
| `COMPILE_SPP` | Parse versioned SPP and publish deterministic bytecode after all required validation. | Engine workspace token, project ID, source/output relative paths and asset-verification mode. |

The Engine passes an opaque `workspace_id` supplied by its workspace authority. Portable request data contains project-relative paths only; no absolute host paths, current directories or caller-controlled process commands are part of this contract.

## Response guarantees

Every response binds:

- request ID and operation ID;
- service identity and contract version;
- exact in-process execution boundary identifier;
- exact relative input paths and SHA-256 values;
- output relative paths, byte lengths and SHA-256 values;
- stable diagnostics with code, severity, message and optional relative source span;
- terminal status: `SUCCEEDED`, `REJECTED`, `FAILED` or `CANCELLED`.

A successful migration/compile response must not be emitted until its output is completely written and its final content identity is available. A rejected/failed/cancelled operation must not publish partial output over the last-known-good result. Cancellation/deadline and worker scheduling are owned by the Engine's job/workspace service; the IDE service must return the corresponding terminal status and cannot create its own worker process.

## Product-process boundary

In the product, the Engine calls these operations directly in-process. The contract does not authorize PowerShell, a language server, a compiler child process, a helper executable, a socket service or a separately installed IDE. PowerShell remains repository regression/CI tooling only.

The current implementation candidate is still a PowerShell repository reference implementation. It does not satisfy the product execution-boundary requirement. The native implementation and runtime observation remain DEFERRED to #17 until the controlling Engine/Compiler gates qualify the required native route.

## Compatibility policy

Any incompatible change requires a new contract version and an explicit coordinated update in the IDE and Engine repositories. Unknown required fields, unsupported operation names and unsupported major contract versions are rejected. The schema is Draft 2020-12 and is checked by the IDE repository's independent focused schema evaluator; the evaluator fails closed on schema keywords it does not implement.
