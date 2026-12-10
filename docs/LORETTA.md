# Loretta

LifeRP uses [Loretta](https://github.com/LorettaDevs/Loretta) (`Loretta.CodeAnalysis.Lua`, MIT) as a build-time GLua parser and validator. It is **not** shipped with the gamemode and is not required to run the server.

Loretta is a C# lexer/parser/analysis/generation toolkit. It does not replace the Garry's Mod Lua runtime, so the executable gamemode remains GLua. The previously used `tools/LorettaCheck` integration is not present in this checkout; the current `tools/test.ps1` uses Lua 5.1 through `lupa` instead.

## What it checks

- Parses every LifeRP Lua file using `LuaSyntaxOptions.All`, the superset that accepts GLua operators, comments and extensions.
- Reports syntax errors with file, line and column.
- Flags identifiers containing `darkrp`, supporting the project's provenance rule.
- Fails the check on parser errors.

It intentionally does not claim to prove runtime correctness, hook behavior, networking, Derma or entity behavior. Those require the dedicated server and client.

## Run it

```powershell
powershell -ExecutionPolicy Bypass -File tools\test.ps1
```

This does not validate GMod-only Lua extensions. Reintroduce the Loretta project before claiming a Loretta pass on future changes.

## NuGet

The previously used project referenced `Loretta.CodeAnalysis.Lua` 0.2.13. No Loretta project or NuGet restore is part of this checkout.

## Why not generated C#?

Loretta can generate Lua, but generated output would still be GLua running inside GMod. The current project keeps reviewed GLua sources and uses Loretta for analysis, which keeps debugging and in-engine inspection direct. A full C#-generated source pipeline can be evaluated separately if the maintenance benefit is demonstrated; it is not part of this pilot.
