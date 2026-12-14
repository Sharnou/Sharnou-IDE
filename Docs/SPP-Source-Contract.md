# Sharnou Project Protocol — SPP source v1

**Grammar identity:** `spp-source/1`  
**Bytecode identity:** `sharnou-bytecode/1`  
**Compiler:** `src/Compile-Spp.ps1`

This contract versions the contents of the existing `.spp` project-handoff source. It does not add a new native file extension or amend the shared Sharnou file-format allowlist.

## Encoding and source framing

SPP source is UTF-8 without BOM, LF-only, with exactly one final LF newline. Maximum source size is 4 MiB. The first non-empty line must be exactly:

```text
// sppVersion: 1
```

Blank lines and full-line comments beginning with `//` are allowed after the version header. Inline comments may begin with `//` after whitespace outside a quoted token. The version header cannot be repeated.

## Lexical rules

Tokens are separated by spaces or tabs. A token may be unquoted or surrounded by double quotes. Quoted strings support only these escapes: `\\`, `\"`, `\n` and `\t`. Unknown escapes, unclosed quotes, raw control characters and characters immediately following a closing quote without whitespace are rejected. There is no shell expansion, environment-variable expansion, command substitution or response-file processing.

Identifiers match `[A-Za-z][A-Za-z0-9_.-]{0,127}`. Numeric coordinates use invariant-culture JSON-style finite numbers; leading zeroes, NaN, infinity, comma decimal separators and overflow are rejected.

## Grammar

The current command subset is deliberately bounded:

```text
source          := version-header newline (blank-or-comment | command newline)*
command         := project-bind
                 | generate-content
                 | actor-spawn
                 | set-position
                 | bind-mesh
                 | texture-ktx2
                 | texture-avif

project-bind    := "project_bind" project-id
generate-content:= "generate_content" text-domain
actor-spawn     := "actor_spawn" identifier
set-position    := "set_pos" finite-number finite-number finite-number
bind-mesh       := "bind_mesh" identifier
texture-ktx2   := "texture_asset" relative-ktx2-path
texture-avif   := "texture_avif" relative-avif-path
```

Exactly one `project_bind honour-war` is required, and it must be the first executable command. Duplicate project binds and duplicate actor IDs are rejected. The current compiler supports only canonical project ID `honour-war`; it does not claim a general multi-project language implementation.

Text domains are non-empty, at most 128 characters and contain no control characters. IDs are stable and case-sensitive. Command order is preserved in emitted bytecode.

## Asset references

`texture_asset` denotes a project-relative `.ktx2` reference. `texture_avif` denotes a project-relative `.avif` raster/2D/UI reference. All referenced files must exist inside the project root; rooted, drive-qualified, UNC, URI, traversal and reparse-point paths are rejected. The compiler records the exact source-relative path, file length and SHA-256 in the build receipt.

This IDE-side check establishes path containment and byte identity only. It does not claim KTX2 payload validation/transcoding, AVIF decoding, GPU upload, asset cooking or Engine runtime support. Engine-owned stages remain authoritative.

## Bytecode and build receipt

The compiler emits the existing `sharnou-bytecode/1` envelope with the established fields:

- `schema`
- `ide_id`
- `engine_id`
- `project_id`
- `source` (project-relative, never absolute)
- `commands`

A separate `sharnou-spp-build-receipt/1` records parser/compiler version, source path/hash/length, bytecode path/hash/length, asset reference hashes and command count. It contains no absolute workspace path or wall-clock timestamp. Equivalent source and asset bytes at identical relative paths produce byte-identical bytecode and receipts across workspaces.

Bytecode and receipt are staged in the destination directory. The prior output is preserved on parse/validation/publication failure; old output and receipt files are restored if the two-file promotion cannot complete. The receipt is evidence of deterministic compilation, not runtime execution.

## Explicit non-goals

This version is not a full Sharnou language frontend. It does not implement modules, functions, types, arbitrary expressions, general scene authoring, animation graphs, materials, physics, networking, gameplay code generation or asset cooking. Unsupported operations fail closed rather than being silently accepted.
