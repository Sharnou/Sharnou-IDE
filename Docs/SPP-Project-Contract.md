# Sharnou Project Protocol — v2 contract

**Contract:** `sharnou-project/2`  
**Schema file:** `schemas/sharnou-project-v2.schema.json`  
**Implementation:** `src/StrictJson.ps1` and `src/ProjectContract.ps1`

## Canonical project identity

Newly created and saved Honour War projects use `sharnou-project/2`. The project identity is `honour-war`; the canonical project repository is Honour War, the Engine repository is `Sharnou/Sharnou-Engine`, and the optional authoring client is `Sharnou/Sharnou-IDE`.

The Engine remains the authoritative game runtime and direct development entry point. The IDE is optional and must not be required to launch `SharnouEngine.exe` or play the standalone game.

## Strict JSON reader

The IDE parser reads raw bytes and decodes UTF-8 with exception-on-invalid-byte behavior. It rejects a UTF-8 BOM, malformed UTF-8, duplicate object keys (ordinal/case-sensitive), malformed escapes, unpaired surrogates, unescaped control characters, invalid JSON numbers, leading zeroes, incomplete fractions/exponents, NaN/Infinity, comments, trailing commas, trailing data, excessive input size, excessive nesting and non-object project roots.

Unknown fields are rejected at each schema object boundary. Unsupported major schemas fail closed. Project validation is read-only; it does not migrate, compile, create directories or rewrite project files.

## Asset contract

- glTF/GLB are authored/interchange/bootstrap scene and geometry source inputs, not final active runtime geometry.
- Runtime geometry requires a versioned Sharnou-native cooked package.
- KTX2 is the canonical 3D texture input/cook container. Validation, transcode/format selection, mip/color-space checks, Engine resource creation and GPU upload are distinct Engine-owned stages.
- AVIF is for raster, 2D and UI imagery.
- FBX/OBJ are conditional source inputs only after a Sharnou-owned importer is registered and independently qualified. No current importer is established.
- Unknown input is preserved for inspection, not silently converted or published.
- Source preservation and explicit non-destructive cook receipts are mandatory.

## v1 migration

`sharnou-project/1` is import-only. Migration is an explicit operation with separate source, output and receipt paths. The implementation preserves the source bytes, rejects unknown fields and unsupported values, emits a v2 manifest and a deterministic receipt. The receipt records source and output SHA-256, source/target schema, migration version, field mappings, defaults, warnings and diagnostics. It contains no wall-clock timestamp or absolute workspace path, so identical source bytes produce identical output and receipt bytes across workspaces.

Known corrections are made explicit in the receipt:
- The legacy exclusive-IDE role is mapped to the optional-authoring-client role.
- The legacy Engine repository field is replaced with the canonical Sharnou Engine repository if it points elsewhere.
- Legacy FBX/OBJ pipeline wording is retained as migration metadata only; it does not register or qualify an importer.
- New geometry/texture source-to-cooked roles are populated from DEC-001–DEC-003.
- New launch and schema-compatibility policy is populated from DEC-004 and DEC-005.

Migration refuses to overwrite existing files. A staged output/receipt pair is published only after both staged files are complete; a failed receipt promotion removes the just-promoted output. The original v1 document is never modified.

## Qualification boundary

This contract and implementation candidate do not prove the Engine asset cooker, KTX2 transcoder, GPU upload, standalone player, Engine executable, or any runtime behavior. A static project validation result is not a runtime pass. The migration remains `IMPLEMENTED_NOT_QUALIFIED` until exact-head Windows tests run and their outputs are reviewed.

The SPP source language and `sharnou-bytecode/1` producer/consumer interface are a separate implementation surface. No change to Engine bytecode consumption is implied by this project-manifest contract.
