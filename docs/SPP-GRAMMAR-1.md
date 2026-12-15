# Sharnou Project Protocol source grammar — sharnou-spp/1

**Status:** repository-reference grammar; native Engine execution remains a separate qualification gate.  
**Encoding:** UTF-8 without BOM.  
**Canonical source fixture:** Honour War `Tools/SharnouIDE/project/full-game.spp`.

## 1. Lexical and resource rules

- Source must be a regular file contained by the selected project root. Reparse points in the root-to-file path are rejected.
- Maximum source size: 1 MiB.
- Maximum token count: 20,000.
- Maximum compiled operation count: 10,000.
- Maximum unquoted token length: 128 Unicode code units.
- Maximum quoted token length: 512 Unicode code units.
- Each operation and all its operands must appear on one physical line.
- Blank lines and whitespace are ignored.
- `//` starts a comment outside a quoted token; comments may follow an operation.
- Quoted operands support exactly `\\\"`, `\\\\`, `\\n`, `\\r`, and `\\t`. Unknown escapes, incomplete escapes, malformed surrogate pairs and unescaped control characters are rejected.
- Numeric operands use invariant-culture decimal-point syntax. NaN, infinity, locale decimal commas and coordinates with absolute value greater than 1,000,000 are rejected.

## 2. Required program prologue

The first non-comment operation must be:

```spp
spp_version 1
```

It must appear exactly once. The next compiled operation must be the canonical project binding:

```spp
project_bind honour-war
```

A source with a missing, repeated, unsupported or late version declaration is rejected. A project binding that is missing, repeated or inconsistent with the selected canonical project ID is rejected.

## 3. Grammar

The EBNF below describes the accepted statement forms. Whitespace separates tokens; quoted values are one token.

```ebnf
program          = version, project_binding, { operation } ;
version          = "spp_version", "1" ;
project_binding  = "project_bind", project_id ;
operation        = generate_content
                 | actor_spawn
                 | set_pos
                 | bind_mesh
                 | texture_asset
                 | texture_avif ;

generate_content = "generate_content", domain ;
actor_spawn      = "actor_spawn", actor_id ;
set_pos          = "set_pos", number, number, number ;
bind_mesh        = "bind_mesh", mesh_id ;
texture_asset    = "texture_asset", relative_path, [ sha256_declaration ] ;
texture_avif     = "texture_avif", avif_relative_path, [ sha256_declaration ] ;
sha256_declaration = "sha256:", 64 * HEX_DIGIT ;
number           = invariant_decimal ;
domain           = quoted_or_unquoted_token ;
project_id       = canonical_project_slug ;
actor_id         = identifier ;
mesh_id          = identifier ;
relative_path    = normalized_project_relative_path ;
avif_relative_path = relative_path_with_lowercase_avif_extension ;
```

### Operand constraints

| Operation | Constraint |
|---|---|
| `generate_content` | Exactly one domain token, 1–96 ASCII letters/digits/spaces/underscore/hyphen/slash; no dot-segment traversal. |
| `actor_spawn` | Exactly one ID matching `[A-Za-z0-9][A-Za-z0-9_-]{0,63}`. |
| `set_pos` | Exactly three finite invariant-culture coordinates, each within ±1,000,000. |
| `bind_mesh` | Exactly one ID matching `[A-Za-z0-9][A-Za-z0-9_.-]{0,127}`. |
| `texture_asset` | One normalized relative path, optionally followed by a declared SHA-256. |
| `texture_avif` | One normalized relative path with lowercase `.avif` extension, optionally followed by a declared SHA-256. |

## 4. Asset integrity

A declared digest uses this syntax:

```spp
texture_avif assets/ui/player.avif sha256:cec67411e9935eff5c9fd54fdb7e7639629b3968cc00c365f552a7122d3b89b2
```

When a digest is declared, compilation always opens the referenced regular file, rejects missing files/reparse-point escapes, computes SHA-256, compares it with the declaration and rejects any mismatch. The observed digest and byte length are emitted in bytecode. The `-VerifyAssets` harness switch additionally hashes and records undeclared asset references.

The sample digest above belongs only to the opaque regression fixture bytes; it is not a claim that those bytes form a valid AVIF image. Real asset decoder validation is outside this grammar/parser test.

## 5. Bytecode binding

Successful parsing emits `sharnou-bytecode/1` and records:

- `source_grammar = sharnou-spp/1`;
- canonical project ID;
- project-relative source path using forward slashes;
- SHA-256 of the exact source bytes;
- ordered operation objects with source line numbers;
- for verified assets, expected and observed SHA-256 plus byte length.

Absolute workspace paths are never serialized. The compiler emits stable operation/property ordering and uses atomic output replacement so a failed compile does not replace the last-known-good bytecode.

## 6. Implemented boundary and exclusions

This grammar currently covers only the six operation types listed above. It does not define loops, expressions, functions, variables, includes, macros, general-purpose scripting, runtime execution, game generation semantics, geometry cooking or GPU resource creation. Unknown operations are hard errors. The parser and PowerShell regression are repository reference tooling; this document does not claim that SharnouEngine.exe contains or executes this grammar implementation.
